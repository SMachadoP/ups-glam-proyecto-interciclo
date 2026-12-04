begin;

insert into public.filters(
 id,name,version,description,parameters,sort_order,active
)
select
 'goku_overlay',
 'Goku',
 1,
 'Composición RGB con transparencia de Goku en el costado inferior derecho; se desbloquea al publicar tres posts.',
 '{}',
 coalesce(max(sort_order),0)+1,
 true
from public.filters
where id <> 'goku_overlay'
on conflict(id) do update set
 name=excluded.name,
 version=excluded.version,
 description=excluded.description,
 parameters=excluded.parameters,
 sort_order=excluded.sort_order,
 active=true;

create table public.forums (
 id text primary key,
 name text not null,
 description text not null,
 sort_order int not null unique
);

insert into public.forums(id,name,description,sort_order) values
 ('logros','Logros','Comparte filtros desbloqueados y otros logros de UPSGlam.',1),
 ('lluvia','¿Llueve en la universidad?','Consulta y comparte cómo está el clima en la UPS.',2),
 ('vacaciones','Vacaciones','Comparte avisos y dudas sobre las vacaciones universitarias.',3)
on conflict(id) do update set
 name=excluded.name,
 description=excluded.description,
 sort_order=excluded.sort_order;

create table public.user_achievements (
 user_id uuid not null references public.profiles(id) on delete cascade,
 achievement_key text not null check(achievement_key='goku_overlay'),
 unlocked_at timestamptz not null default now(),
 primary key(user_id,achievement_key)
);

create table public.forum_posts (
 id uuid primary key default gen_random_uuid(),
 forum_id text not null references public.forums(id),
 user_id uuid not null references public.profiles(id) on delete cascade,
 title text not null check(length(title) between 1 and 120),
 body text not null check(length(body) between 1 and 2000),
 achievement_key text,
 created_at timestamptz not null default now(),
 check(achievement_key is null or (achievement_key='goku_overlay' and forum_id='logros'))
);

create index forum_posts_time on public.forum_posts(forum_id,created_at desc);
create unique index forum_achievement_once
 on public.forum_posts(user_id,achievement_key)
 where achievement_key is not null;

alter table public.forums enable row level security;
alter table public.user_achievements enable row level security;
alter table public.forum_posts enable row level security;

grant all on public.forums,public.user_achievements,public.forum_posts to service_role;
grant select on public.forums,public.user_achievements,public.forum_posts to authenticated;
grant insert(forum_id,user_id,title,body) on public.forum_posts to authenticated;

create policy forums_read on public.forums
 for select to authenticated using(true);
create policy achievements_own_read on public.user_achievements
 for select to authenticated using(user_id=auth.uid());
create policy forum_posts_read on public.forum_posts
 for select to authenticated using(true);
create policy forum_posts_insert on public.forum_posts
 for insert to authenticated with check(user_id=auth.uid() and achievement_key is null);

create function public.unlock_goku_after_third_post()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 post_count bigint;
 display_name text;
begin
 select count(*) into post_count
 from public.posts
 where user_id=new.user_id;

 if post_count >= 3 then
  insert into public.user_achievements(user_id,achievement_key)
  values(new.user_id,'goku_overlay')
  on conflict(user_id,achievement_key) do nothing;

  if found then
   select p.display_name into display_name
   from public.profiles p
   where p.id=new.user_id;

   insert into public.forum_posts(
    forum_id,user_id,title,body,achievement_key
   ) values (
    'logros',
    new.user_id,
    '¡Filtro Goku desbloqueado!',
    coalesce(display_name,'Usuario UPS') ||
      ' publicó 3 posts y desbloqueó el filtro especial Goku.',
    'goku_overlay'
   )
   on conflict(user_id,achievement_key)
    where achievement_key is not null do nothing;
  end if;
 end if;

 return new;
end;
$$;

create trigger unlock_goku_after_third_post
 after insert on public.posts
 for each row execute function public.unlock_goku_after_third_post();

insert into public.user_achievements(user_id,achievement_key)
select user_id,'goku_overlay'
from public.posts
group by user_id
having count(*) >= 3
on conflict(user_id,achievement_key) do nothing;

insert into public.forum_posts(
 forum_id,user_id,title,body,achievement_key
)
select
 'logros',
 a.user_id,
 '¡Filtro Goku desbloqueado!',
 coalesce(p.display_name,'Usuario UPS') ||
   ' publicó 3 posts y desbloqueó el filtro especial Goku.',
 'goku_overlay'
from public.user_achievements a
join public.profiles p on p.id=a.user_id
where a.achievement_key='goku_overlay'
on conflict(user_id,achievement_key)
 where achievement_key is not null do nothing;

do $$begin
 if not exists(
  select 1 from pg_publication_tables
  where pubname='supabase_realtime'
    and schemaname='public'
    and tablename='forum_posts'
 ) then
  alter publication supabase_realtime add table public.forum_posts;
 end if;
end;$$;

commit;
