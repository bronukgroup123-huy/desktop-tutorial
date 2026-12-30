// Fixed public/customer hosts. Configuration is read only by the Edge runtime.
export function openMeteoUrl(path:"forecast"|"elevation",params:URLSearchParams,key?:string):string {
  const apiKey=key??Deno.env.get("OPEN_METEO_API_KEY")??"";
  const q=new URLSearchParams(params);
  q.delete("apikey");
  if(apiKey.trim())q.set("apikey",apiKey.trim());
  return `https://${apiKey.trim()?"customer-api":"api"}.open-meteo.com/v1/${path}?${q}`;
}
