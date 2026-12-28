import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/uuid.dart';
import '../../data/api/api_exception.dart';
import '../../data/api/session_identity.dart';
import '../../data/models/analysis.dart';
import '../../data/providers.dart';
import '../analysis/analysis_square.dart';
import '../analysis/forest_area.dart';
import '../pro/pro_screen.dart';

class AreaCompareScreen extends ConsumerStatefulWidget {
  const AreaCompareScreen({super.key, required this.areas, required this.dates, required this.session});
  final List<AnalysisArea> areas;
  final List<String> dates;
  final Object? session;

  @override
  ConsumerState<AreaCompareScreen> createState() => _AreaCompareScreenState();
}

class _AreaCompareScreenState extends ConsumerState<AreaCompareScreen> {
  late final Set<String> _ids = widget.areas.map((a) => a.id).toSet();
  Object? get _session => widget.session;
  List<String> get _dates => widget.dates;
  late String? _date = _dates.firstOrNull;
  String _requestId = uuidV4();
  bool _busy = false;
  AreaComparison? _result;
  String? _error;

  bool get _sameSession => _session != null &&
      _session == sessionKey(ref.read(authRepositoryProvider).accessToken);

  void _changed() {
    _requestId = uuidV4();
    _result = null;
    _error = null;
  }

  Future<void> _compare() async {
    if (_busy || _ids.length < 2 || _date == null || !_sameSession) return;
    setState(() { _busy = true; _error = null; });
    try {
      final me = ref.read(meProvider).valueOrNull;
      final forests = <String, dynamic>{};
      for (final area in widget.areas.where((a) => _ids.contains(a.id))) {
        final slug = me?.slugForRegion(area.regionId);
        if (slug == null) continue;
        final zones = ref.read(regionForestsProvider(slug)).valueOrNull?.zones;
        if (zones != null && zones.isNotEmpty) {
          forests[area.id] = forestInSquare(zones, squareAround(area.center, area.sizeKm)).toJson();
        }
      }
      if (!_sameSession) return;
      final result = await ref.read(analysisRepositoryProvider).compareAreas(
        _ids.toList(), _date!, _requestId, forests: forests,
      );
      if (!mounted || !_sameSession) return;
      ref.invalidate(analysisOverviewProvider);
      setState(() => _result = result);
    } on ApiException catch (e) {
      if (!mounted || !_sameSession) return;
      if (e.code == 'pro_required') openPro(context, 'Порівняння ділянок');
      setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted && _sameSession) setState(() => _error = 'Не вдалося порівняти ділянки. Спробуйте ще раз.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authStateProvider);
    final same = _sameSession;
    return Scaffold(
      appBar: AppBar(title: const Text('Порівняння ділянок')),
      body: !same ? const Center(child: Text('Сесію змінено. Поверніться до прогнозу.')) :
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Оберіть дві або три ділянки і дату. Порівняння витрачає один аналіз кожної ділянки.'),
          for (final area in widget.areas)
            CheckboxListTile(
              title: Text(area.title),
              subtitle: Text(area.usage?.label ?? area.sizeLabel),
              value: _ids.contains(area.id),
              onChanged: _busy ? null : (value) => setState(() {
                if (value == true) { _ids.add(area.id); } else { _ids.remove(area.id); }
                _changed();
              }),
            ),
          if (_dates.isEmpty) const Text('Спочатку оновіть прогноз ділянок.')
          else DropdownButtonFormField<String>(
            initialValue: _date,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Дата прогнозу'),
            items: [for (final day in _dates) DropdownMenuItem(value: day, child: Text(day))],
            onChanged: _busy ? null : (value) => setState(() { _date = value; _changed(); }),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || _ids.length < 2 || _date == null || _result != null ? null : _compare,
            child: Text(_busy ? 'Порівнюємо…' : _error != null ? 'Повторити' : 'Порівняти'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (_result case final result?) ...[
            const SizedBox(height: 16),
            Text(result.summaryLabel, style: Theme.of(context).textTheme.titleLarge),
            for (final item in result.ranking)
              ListTile(title: Text('${item.rank}. ${item.title}'),
                subtitle: Text([item.levelLabel, item.speciesLabel].whereType<String>().join(' · '))),
            const Text('Прогноз орієнтовний. Перед виїздом перевірте погоду й безпеку місцевості.'),
          ],
        ],
      ),
    );
  }
}
