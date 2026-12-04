begin;

alter table public.profiles
 add column avatar_job_id uuid
 references public.processing_jobs(id) on delete set null;

create index profiles_avatar_job
 on public.profiles(avatar_job_id)
 where avatar_job_id is not null;

commit;
