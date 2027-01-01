#!/usr/bin/env bash
# Дві публікації сусідніх знахідок одного автора в справді одночасних транзакціях (міграція 20270101130000).
# new — виклик чинної v1-picks (з p_shift_seen), old — версії, яка ще працює хвилину-другу під час оновлення.
# Перша транзакція відкрита, поки друга, з уже застарілим розрахунком, чекає на блокування автора.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <postgres-connection-string>" >&2
  exit 2
fi

database_url=$1
tmp_dir=$(mktemp -d)
trap 'psql "$database_url" -q -c "DELETE FROM auth.users WHERE email LIKE '\''shift-pair-%@test.local'\''" >/dev/null 2>&1 || true; rm -rf "$tmp_dir"' EXIT

sql() { psql "$database_url" -v ON_ERROR_STOP=1 -Atq "$@"; }

region=$(sql -F ' ' -c "SELECT id, extensions.ST_Y(c), extensions.ST_X(c) FROM
  (SELECT id, extensions.ST_PointOnSurface(polygon::extensions.geometry) c FROM public.regions ORDER BY id LIMIT 1) q")
read -r region_id lat lng <<<"$region"

# operation <new|old> <create|update> <user> <pick> <display lat> <seen>
operation() {
  local seen=''
  if [ "$1" = new ]; then seen=", p_shift_seen => $6"; fi
  if [ "$2" = create ]; then
    echo "SELECT public.create_pick_guarded(p_id => '$4', p_user_id => '$3', p_client_id => '$4', p_lat => $lat, p_lng => $lng,
      p_photo_path => 'picks/$4.jpg', p_visibility => 'public', p_species_id => 'boletus_edulis', p_description => NULL,
      p_ai_check => '{\"subject\":\"mushroom\"}', p_twin_alert => false, p_captured_at => now(), p_display_lat => $5, p_display_lng => $lng$seen)"
  else
    echo "SELECT public.update_pick_guarded(p_user_id => '$3', p_pick_id => '$4', p_visibility => 'public', p_set_description => false,
      p_description => NULL, p_display_lat => $5, p_display_lng => $lng, p_ai_check => '{\"subject\":\"mushroom\"}'$seen)"
  fi
}

fail() { echo "✗ $1" >&2; exit 1; }

pair() {
  local first_version=$1 first_kind=$2 second_version=$3 second_kind=$4 name="$1 $2 + $3 $4"
  local user first second log="$tmp_dir/$1$2$3$4" app="shift_$1$2$3$4"
  user=$(sql -c 'SELECT gen_random_uuid()'); first=$(sql -c 'SELECT gen_random_uuid()'); second=$(sql -c 'SELECT gen_random_uuid()')
  sql -c "INSERT INTO auth.users (id, email) VALUES ('$user', 'shift-pair-$user@test.local');
          UPDATE public.users SET rating = 5000, home_region_id = $region_id WHERE id = '$user';"
  local kind pick
  for pick in "$first_kind $first" "$second_kind $second"; do
    read -r kind pick <<<"$pick"
    [ "$kind" = create ] || sql -c "INSERT INTO public.mushroom_picks (id, user_id, geom, mushroom_type, species_id, pick_type, verification_status)
      VALUES ('$pick', '$user', extensions.ST_SetSRID(extensions.ST_MakePoint($lng, $lat), 4326)::extensions.geography,
              'boletus_edulis', 'boletus_edulis', 'private', 'pending')"
  done

  # обидві прочитали «поруч нічого немає»
  local id1=NULL id2=NULL
  [ "$first_kind" = create ] || id1="'$first'"
  [ "$second_kind" = create ] || id2="'$second'"
  seen() { echo "jsonb_build_object('lat', $lat, 'lng', $lng, 'pick_id', $1::text, 'known', $2)"; }

  sql -c "SET application_name = '$app'" -c BEGIN \
    -c "$(operation "$first_version" "$first_kind" "$user" "$first" "$lat + 0.0036" "$(seen "$id1" "'[]'::jsonb")")" \
    -c 'SELECT pg_sleep(2)' -c COMMIT >"$log.first" 2>&1 &
  local holder=$! ready=false
  for _ in $(seq 1 100); do
    if [ "$(sql -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$app' AND wait_event = 'PgSleep'")" = 1 ]; then ready=true; break; fi
    sleep 0.1
  done
  [ "$ready" = true ] || { cat "$log.first" >&2; fail "$name: перша публікація не дійшла до точки синхронізації"; }
  local answer
  answer=$(sql -c "$(operation "$second_version" "$second_kind" "$user" "$second" "$lat - 0.0036" "$(seen "$id2" "'[]'::jsonb")")")
  wait "$holder" || { cat "$log.first" >&2; fail "$name: перша публікація"; }

  local shifts="jsonb_array_length(public.pick_neighbour_displays('$user', $lat, $lng))"
  local published="(SELECT count(*) FROM public.mushroom_picks WHERE user_id = '$user' AND pick_type = 'public')"
  if [ "$second_version" = old ]; then
    # Стара версія не звіряє: як і до міграції, публікація успішна, а зсув може бути другим. Доступність важливіша.
    [ "$(sql -c "SELECT $published, $shifts")" = '2|2' ] || fail "$name: стара версія мала працювати як раніше: $answer"
    echo "✓ $name: опубліковано, як до міграції"
    return
  fi
  [ "$(sql -c "SELECT '$answer'::jsonb ->> 'code'")" = shift_changed ] || fail "$name: очікували shift_changed: $answer"
  [ "$(sql -c "SELECT $published")" = 1 ] || fail "$name: відмова щось записала"

  # Перерахунок зі зсувом першої точки — рівно те, що робить v1-picks.
  local known="public.pick_neighbour_displays('$user', $lat, $lng, $id2)"
  answer=$(sql -c "$(operation new "$second_kind" "$user" "$second" "($known -> 0 ->> 'lat')::float8" "$(seen "$id2" "$known")")")
  [ "$(sql -c "SELECT $published, $shifts")" = '2|1' ] || fail "$name: після перерахунку мав бути один зсув: $answer"

  # Приватна й знову публічна — те саме місце.
  local place="SELECT extensions.ST_AsText(display_geom) FROM public.mushroom_picks WHERE id = '$second'" before
  before=$(sql -c "$place")
  sql -c "SELECT public.update_pick_guarded('$user', '$second', 'private', false, NULL, NULL, NULL, NULL)" >/dev/null
  known="public.pick_neighbour_displays('$user', $lat, $lng, '$second')"
  [ "$(sql -c "SELECT $known -> 0 ->> 'own'")" = true ] || fail "$name: зсув точки забуто"
  sql -c "$(operation new update "$user" "$second" "($known -> 0 ->> 'lat')::float8" "$(seen "'$second'" "$known")")" >/dev/null
  [ -n "$before" ] && [ "$(sql -c "$place")" = "$before" ] || fail "$name: повторна публікація змінила місце"
  echo "✓ $name: один зсув, повторна публікація на тому самому місці"
}

pids=()
for first in 'new create' 'new update' 'old create' 'old update'; do
  for second in 'new create' 'new update' 'old create' 'old update'; do
    # shellcheck disable=SC2086
    pair $first $second & pids+=($!)
  done
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=1; done
exit "$status"
