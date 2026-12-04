-- UPSGlam: ejecutar una sola vez en un proyecto NUEVO, SQL Editor de Supabase.
-- No contiene usuarios, contraseñas ni claves. Nunca ejecutar sobre tablas de otra app.
begin;
create extension if not exists pgcrypto;
create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 display_name text not null check(length(display_name) between 1 and 60),
 bio text not null default '' check(length(bio)<=300),created_at timestamptz not null default now()
);
create function public.create_profile() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,display_name) values(new.id,left(coalesce(nullif(new.raw_user_meta_data->>'display_name',''),'Usuario UPS'),60));
 return new;
end;$$;
create trigger create_user_profile after insert on auth.users for each row execute function public.create_profile();
-- También cubre usuarios creados antes de ejecutar esta migración.
insert into public.profiles(id,display_name) select id,'Usuario UPS' from auth.users on conflict do nothing;
create table public.filters (
 id text primary key,name text not null,version int not null default 1,description text not null,
 parameters jsonb not null default '{}',sort_order int not null unique,active boolean not null default true
);
create table public.processing_jobs (
 id uuid primary key,user_id uuid not null references public.profiles(id) on delete cascade,
 filter_id text not null references public.filters(id),filter_version int not null,
 parameters jsonb not null default '{}',threads int not null check(threads in(128,256,512)),
 status text not null check(status in('queued','running','completed','failed','rejected')),
 original_path text,result_path text,sha256_result text,error text,
 created_at timestamptz not null default now(),finished_at timestamptz,
 unique(id,user_id),check(status<>'completed' or (original_path is not null and result_path is not null and sha256_result is not null))
);
create index jobs_owner_time on public.processing_jobs(user_id,created_at desc);
create table public.gpu_metrics (
 request_id uuid primary key,user_id uuid not null,
 width int not null check(width>0),height int not null check(height>0),
 block jsonb not null check(jsonb_array_length(block)=3),grid jsonb not null check(jsonb_array_length(grid)=3),
 total_threads bigint not null check(total_threads>0),kernel_ms double precision not null check(kernel_ms>=0),
 details jsonb not null,foreign key(request_id,user_id) references public.processing_jobs(id,user_id) on delete cascade
);
create table public.posts (
 id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,
 job_id uuid not null unique,caption text not null check(length(caption) between 1 and 1000),
 created_at timestamptz not null default now(),
 foreign key(job_id,user_id) references public.processing_jobs(id,user_id) on delete cascade
);
create index posts_time on public.posts(created_at desc);
create function public.check_completed_post() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.processing_jobs where id=new.job_id and user_id=new.user_id and status='completed') then
 raise exception 'Solo se pueden publicar resultados propios completados';end if;
 return new;
end;$$;
create trigger post_completed before insert or update on public.posts for each row execute function public.check_completed_post();
create table public.likes (
 post_id uuid not null references public.posts(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now(),primary key(post_id,user_id)
);
create table public.comments (
 id uuid primary key default gen_random_uuid(),post_id uuid not null references public.posts(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 body text not null check(length(body) between 1 and 1000),created_at timestamptz not null default now()
);
create index comments_post_time on public.comments(post_id,created_at);
alter table public.profiles enable row level security;
alter table public.filters enable row level security;
alter table public.processing_jobs enable row level security;
alter table public.gpu_metrics enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
-- Principio de mínimo privilegio. Historial y métricas se escriben SOLO desde WebFlux.
revoke all on public.profiles,public.filters,public.processing_jobs,public.gpu_metrics,public.posts,public.likes,public.comments from anon,authenticated;
grant usage on schema public to authenticated,service_role;
grant all on public.profiles,public.filters,public.processing_jobs,public.gpu_metrics,public.posts,public.likes,public.comments to service_role;
grant select on public.profiles,public.filters,public.processing_jobs,public.gpu_metrics,public.posts,public.likes,public.comments to authenticated;
grant update(display_name,bio) on public.profiles to authenticated;
grant insert,delete on public.posts,public.likes,public.comments to authenticated;
grant update(caption) on public.posts to authenticated;
create policy profiles_read on public.profiles for select to authenticated using(true);
create policy profiles_own on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy filters_read on public.filters for select to authenticated using(true);
create policy jobs_own_read on public.processing_jobs for select to authenticated using(user_id=auth.uid());
create policy metrics_own_read on public.gpu_metrics for select to authenticated using(user_id=auth.uid());
create policy posts_read on public.posts for select to authenticated using(true);
create policy posts_insert on public.posts for insert to authenticated with check(user_id=auth.uid());
create policy posts_update on public.posts for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy posts_delete on public.posts for delete to authenticated using(user_id=auth.uid());
create policy likes_read on public.likes for select to authenticated using(true);
create policy likes_insert on public.likes for insert to authenticated with check(user_id=auth.uid());
create policy likes_delete on public.likes for delete to authenticated using(user_id=auth.uid());
create policy comments_read on public.comments for select to authenticated using(true);
create policy comments_insert on public.comments for insert to authenticated with check(user_id=auth.uid());
create policy comments_delete on public.comments for delete to authenticated using(user_id=auth.uid());
-- Bucket privado. Las escrituras son del backend; lectura propia o de resultado publicado.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('upsglam','upsglam',false,52428800,array['image/png']);
create policy own_or_published_images on storage.objects for select to authenticated using(
 bucket_id='upsglam' and (
  (storage.foldername(name))[1]=auth.uid()::text or
  exists(select 1 from public.posts p where p.user_id::text=(storage.foldername(name))[1]
   and p.job_id::text=(storage.foldername(name))[2] and storage.filename(name)='result.png')
 ));
-- No permisos de inserción/eliminación a clientes en Storage. Backend usa clave secreta.
do $$declare t text;begin
 foreach t in array array['posts','likes','comments'] loop
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
   execute format('alter publication supabase_realtime add table public.%I',t);
  end if;
 end loop;
end;$$;
commit;
