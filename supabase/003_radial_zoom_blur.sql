-- Migración segura para conservar trabajos históricos que todavía referencian gabor.
begin;
alter table public.filters
 add column if not exists active boolean not null default true;

update public.filters
 set active=false,
     sort_order=(select coalesce(max(sort_order),0)+1 from public.filters)
 where id='gabor' and (active=true or sort_order=5);

insert into public.filters(id,name,version,description,parameters,sort_order,active)
values(
 'radial_zoom_blur',
 'Desenfoque Zoom Radial',
 1,
 'Promedio bilineal de 9 muestras por canal hacia el centro; convolución radial espacialmente variable, intensidad fija 0.2.',
 '{"strength": {"default": 0.2, "min": 0.05, "max": 0.5}}',
 5,
 true
)
on conflict(id) do update set
 name=excluded.name,
 version=excluded.version,
 description=excluded.description,
 parameters=excluded.parameters,
 sort_order=excluded.sort_order,
 active=true;
commit;
