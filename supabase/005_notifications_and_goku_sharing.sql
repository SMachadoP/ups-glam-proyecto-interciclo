begin;

alter table public.forum_posts
 add column source_post_id uuid unique
 references public.posts(id) on delete set null;
alter table public.forum_posts
 add column comments_count integer not null default 0
 check(comments_count>=0);

create table public.forum_comments (
 id uuid primary key default gen_random_uuid(),
 forum_post_id uuid not null references public.forum_posts(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 body text not null check(length(body) between 1 and 1000),
 created_at timestamptz not null default now()
);

create index forum_comments_post_time
 on public.forum_comments(forum_post_id,created_at);

update public.forum_posts fp
set comments_count=(
 select count(*) from public.forum_comments fc
 where fc.forum_post_id=fp.id
);

create table public.notifications (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 actor_id uuid references public.profiles(id) on delete set null,
 type text not null check(type in (
  'post_like','post_comment','achievement_unlocked','forum_comment'
 )),
 body text not null check(length(body) between 1 and 500),
 post_id uuid references public.posts(id) on delete cascade,
 forum_post_id uuid references public.forum_posts(id) on delete cascade,
 achievement_key text,
 read_at timestamptz,
 created_at timestamptz not null default now(),
 check(type<>'post_like' or post_id is not null),
 check(type<>'post_comment' or post_id is not null),
 check(type<>'forum_comment' or forum_post_id is not null),
 check(type<>'achievement_unlocked' or achievement_key is not null)
);

create index notifications_recipient_time
 on public.notifications(recipient_id,created_at desc);
create index notifications_unread
 on public.notifications(recipient_id,created_at desc)
 where read_at is null;
create unique index notifications_achievement_once
 on public.notifications(recipient_id,achievement_key)
 where type='achievement_unlocked';

alter table public.forum_comments enable row level security;
alter table public.notifications enable row level security;

grant all on public.forum_comments,public.notifications to service_role;
grant select on public.forum_comments,public.notifications to authenticated;
grant insert(forum_post_id,user_id,body) on public.forum_comments to authenticated;
grant delete on public.forum_comments to authenticated;
grant update(read_at) on public.notifications to authenticated;

create policy forum_comments_read on public.forum_comments
 for select to authenticated using(true);
create policy forum_comments_insert on public.forum_comments
 for insert to authenticated with check(user_id=auth.uid());
create policy forum_comments_delete on public.forum_comments
 for delete to authenticated using(user_id=auth.uid());
create policy notifications_read_own on public.notifications
 for select to authenticated using(recipient_id=auth.uid());
create policy notifications_mark_read_own on public.notifications
 for update to authenticated using(recipient_id=auth.uid())
 with check(recipient_id=auth.uid());

create function public.share_goku_post_in_forum()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 filter_id text;
 unlocked boolean;
begin
 select j.filter_id into filter_id
 from public.processing_jobs j
 where j.id=new.job_id;

 if filter_id <> 'goku_overlay' then
  return new;
 end if;

 select exists(
  select 1 from public.user_achievements a
  where a.user_id=new.user_id and a.achievement_key='goku_overlay'
 ) into unlocked;

 if unlocked then
  insert into public.forum_posts(
   forum_id,user_id,title,body,source_post_id
  ) values (
   'logros',
   new.user_id,
   'Foto con el filtro Goku',
   'Logro desbloqueado fase SuperSayan',
   new.id
  )
  on conflict(source_post_id) do nothing;
 end if;

 return new;
end;
$$;

create trigger share_goku_post_after_publish
 after insert on public.posts
 for each row execute function public.share_goku_post_in_forum();

insert into public.forum_posts(
 forum_id,user_id,title,body,source_post_id
)
select
 'logros',
 p.user_id,
 'Foto con el filtro Goku',
 'Logro desbloqueado fase SuperSayan',
 p.id
from public.posts p
join public.processing_jobs j on j.id=p.job_id
join public.user_achievements a
 on a.user_id=p.user_id and a.achievement_key='goku_overlay'
where j.filter_id='goku_overlay'
on conflict(source_post_id) do nothing;

create function public.notify_post_like()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 recipient uuid;
begin
 select p.user_id into recipient from public.posts p where p.id=new.post_id;
 if recipient is null or recipient=new.user_id then return new; end if;
 insert into public.notifications(recipient_id,actor_id,type,body,post_id)
 values(
  recipient,new.user_id,'post_like',
  'Le gustó tu publicación.',
  new.post_id
 );
 return new;
end;
$$;

create trigger notify_after_post_like
 after insert on public.likes
 for each row execute function public.notify_post_like();

create function public.notify_post_comment()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 recipient uuid;
begin
 select p.user_id into recipient from public.posts p where p.id=new.post_id;
 if recipient is null or recipient=new.user_id then return new; end if;
 insert into public.notifications(recipient_id,actor_id,type,body,post_id)
 values(
  recipient,new.user_id,'post_comment',
  'Comentó en tu publicación.',
  new.post_id
 );
 return new;
end;
$$;

create trigger notify_after_post_comment
 after insert on public.comments
 for each row execute function public.notify_post_comment();

create function public.notify_achievement_unlocked()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 message text;
begin
 if new.achievement_key='goku_overlay' then
  message='Desbloqueaste el filtro especial Goku al publicar 3 posts.';
 else
  message='Desbloqueaste un logro.';
 end if;

 insert into public.notifications(
  recipient_id,type,body,achievement_key
 ) values (
  new.user_id,'achievement_unlocked',message,new.achievement_key
 )
 on conflict(recipient_id,achievement_key)
  where type='achievement_unlocked' do nothing;

 return new;
end;
$$;

create trigger notify_after_achievement
 after insert on public.user_achievements
 for each row execute function public.notify_achievement_unlocked();

insert into public.notifications(
 recipient_id,type,body,achievement_key
)
select
 a.user_id,
 'achievement_unlocked',
 'Desbloqueaste el filtro especial Goku al publicar 3 posts.',
 a.achievement_key
from public.user_achievements a
where a.achievement_key='goku_overlay'
on conflict(recipient_id,achievement_key)
 where type='achievement_unlocked' do nothing;

create function public.notify_forum_comment()
returns trigger language plpgsql security definer set search_path='' as $$
declare
 recipient uuid;
begin
 select p.user_id into recipient
 from public.forum_posts p
 where p.id=new.forum_post_id;
 if recipient is null or recipient=new.user_id then return new; end if;
 insert into public.notifications(
  recipient_id,actor_id,type,body,forum_post_id
 ) values (
  recipient,new.user_id,'forum_comment',
  'Comentó en tu publicación del foro.',
  new.forum_post_id
 );
 return new;
end;
$$;

create trigger notify_after_forum_comment
 after insert on public.forum_comments
 for each row execute function public.notify_forum_comment();

create function public.update_forum_comment_count()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='INSERT' then
  update public.forum_posts
  set comments_count=comments_count+1
  where id=new.forum_post_id;
  return new;
 end if;

 update public.forum_posts
 set comments_count=greatest(comments_count-1,0)
 where id=old.forum_post_id;
 return old;
end;
$$;

create trigger count_forum_comment_insert
 after insert on public.forum_comments
 for each row execute function public.update_forum_comment_count();
create trigger count_forum_comment_delete
 after delete on public.forum_comments
 for each row when (pg_trigger_depth()=0)
 execute function public.update_forum_comment_count();

do $$begin
 if not exists(
  select 1 from pg_publication_tables
  where pubname='supabase_realtime'
    and schemaname='public'
    and tablename='forum_comments'
 ) then
  alter publication supabase_realtime add table public.forum_comments;
 end if;
 if not exists(
  select 1 from pg_publication_tables
  where pubname='supabase_realtime'
    and schemaname='public'
    and tablename='notifications'
 ) then
  alter publication supabase_realtime add table public.notifications;
 end if;
end;$$;

commit;
