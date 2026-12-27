
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.profiles(
  id uuid primary key references auth.users on delete cascade,
  name text not null, cls text not null, look smallint not null default 0,
  id_checked boolean not null default false, suspended boolean not null default false,
  created_at timestamptz not null default now());
create table private.admins(user_id uuid primary key references auth.users on delete cascade);
create table private.welcomed(h text primary key);
create table private.listings(
  user_id uuid primary key references private.profiles on delete cascade,
  subj text not null, topics text not null default '', bio text not null default '',
  langs jsonb not null, cov jsonb not null default '[]', av jsonb not null,
  one boolean not null, grp boolean not null,
  p_one int check (p_one between 1 and 10000), p_grp int check (p_grp between 1 and 10000), credit boolean not null default true, /* rupees an hour; students pay tutors directly */
  updated_at timestamptz not null default now());
create table private.bookings(
  id uuid primary key default gen_random_uuid(),
  tutor uuid not null references private.profiles on delete cascade,
  student uuid references private.profiles on delete set null,
  subj text not null, topic text not null default '', fmt text not null check (fmt in ('one','group')),
  pay text not null default 'credit' check (pay in ('money','credit')), /* money is only recorded here, PeerUp never handles it */
  amt numeric(7,1) not null check (amt>0), at timestamptz not null,
  state text not null default 'new' check (state in ('new','up','done','no','off')),
  link text, stars smallint check (stars between 1 and 5), review text, created_at timestamptz not null default now(),
  check (tutor<>student));
create index on private.bookings(tutor,at);
create index on private.bookings(student,at);
create table private.messages(
  id bigint generated always as identity primary key,
  sender uuid not null references private.profiles on delete cascade,
  recipient uuid not null references private.profiles on delete cascade,
  body text not null, link text, created_at timestamptz not null default now(), read_at timestamptz);
create index on private.messages(sender,recipient,id);
create index on private.messages(recipient,sender,id);
create table private.ledger(
  id bigint generated always as identity primary key,
  user_id uuid not null references private.profiles on delete cascade,
  amt numeric(5,1) not null, kind text not null check (kind in ('join','book','refund','teach')),
  what text not null, booking uuid references private.bookings on delete set null,
  created_at timestamptz not null default now());
create index on private.ledger(user_id);
create unique index on private.ledger(booking,kind);
create table private.blocks(
  blocker uuid references private.profiles on delete cascade,
  blocked uuid references private.profiles on delete cascade, primary key(blocker,blocked));
create index on private.blocks(blocked);
create table private.reports(
  id bigint generated always as identity primary key,
  reporter uuid references private.profiles on delete set null,
  reported uuid references private.profiles on delete set null,
  reporter_name text not null, reported_name text not null,
  reason text not null, chat jsonb not null default '[]', resolved boolean not null default false,
  created_at timestamptz not null default now());
create index on private.reports(reporter);
create index on private.reports(reported);

alter table private.profiles enable row level security;
alter table private.admins enable row level security;
alter table private.welcomed enable row level security;
alter table private.listings enable row level security;
alter table private.bookings enable row level security;
alter table private.messages enable row level security;
alter table private.ledger enable row level security;
alter table private.blocks enable row level security;
alter table private.reports enable row level security;

/* ---- helpers ---- */
create function private.ms(t timestamptz) returns bigint language sql immutable set search_path='' as $$ select (extract(epoch from t)*1000)::bigint $$;

create function private.me() returns uuid language plpgsql stable set search_path='' as $$
declare v uuid := auth.uid(); s boolean;
begin
  if v is null then raise exception 'Please log in first.'; end if;
  if not exists(select 1 from auth.users u where u.id=v and u.email_confirmed_at is not null) then raise exception 'Please confirm your email first.'; end if;
  select suspended into s from private.profiles where id=v;
  if s is null then raise exception 'Finish setting up your profile first.'; end if;
  if s then raise exception 'Your account is paused after a safety report.'; end if;
  return v;
end $$;

create function private.is_blocked(a uuid,b uuid) returns boolean language sql stable set search_path='' as $$
  select exists(select 1 from private.blocks where (blocker=a and blocked=b) or (blocker=b and blocked=a)) $$;

create function private.balance(u uuid) returns numeric language sql stable set search_path='' as $$
  select coalesce(sum(amt),0) from private.ledger where user_id=u $$;

create function private.problem(x text) returns text language plpgsql immutable set search_path='' as $$
declare rude constant text := '\y(idiots?|morons?|losers?|ugly|fatso|loner|shut up|hate you|kill yourself|kys|go die|nobody likes you|(stupid|dumb)(?!\s+(question|doubt|mistake))|fuck\w*|shit\w*|bitch\w*|bastard\w*|asshole\w*|sluts?|whores?)\y';
begin
  if x ~* rude or translate(x,'@$0134','asoiea') ~* rude then return 'That could hurt someone. Please say it more kindly.'; end if;
  if x ~ '\+\d{1,3}[\s-]?\d{5}[\s-]?\d{5}|(?<![\d.])\d{10,13}\y|\y\d{5}[\s-]\d{5}\y|\y\d{3}[\s-]\d{3}[\s-]\d{4}\y' then return 'Phone numbers are not allowed. Keep the chat on PeerUp.'; end if;
  if x ~* 'https?:|www\.|[^\s@]+@[^\s@]+\.\w+' or x ~ '\y[\w-]+\.(com|in|net|org|me|io|gg|co|app)\y' then return 'Links and email addresses are not allowed.'; end if;
  if x ~* '\y(instagram|insta|whats\s?app|snapchat|telegram|discord|facebook|tiktok)\y' then return 'Please keep the chat on PeerUp instead of moving to another app.'; end if;
  return null;
end $$;

create function private.check_text(x text) returns void language plpgsql immutable set search_path='' as $$
declare p text := private.problem(coalesce(x,'')); begin if p is not null then raise exception '%',p; end if; end $$;

create function private.refund(b private.bookings) returns void language sql set search_path='' as $$
  insert into private.ledger(user_id,amt,kind,what,booking) select b.student,b.amt,'refund','Refund: '||b.subj||' class',b.id where b.student is not null and b.pay='credit'
  on conflict do nothing $$;
create function private.pay(b private.bookings) returns void language sql set search_path='' as $$
  insert into private.ledger(user_id,amt,kind,what,booking) select b.tutor,b.amt,'teach','Taught '||b.subj,b.id where b.pay='credit' on conflict do nothing $$;

/* unanswered requests expire with a refund; accepted classes complete by themselves after 3 days */
create function private.settle(u uuid) returns void language plpgsql set search_path='' as $$
declare b private.bookings;
begin
  for b in select * from private.bookings where (tutor=u or student=u) and ((state='new' and at<=now()) or (state='up' and at<now()-interval '3 days')) for update skip locked loop
    if b.state='new' then update private.bookings set state='off' where id=b.id; perform private.refund(b);
    else update private.bookings set state='done' where id=b.id; perform private.pay(b); end if;
  end loop;
end $$;

create function private.drop_between(a uuid,o uuid) returns void language plpgsql set search_path='' as $$
declare b private.bookings;
begin
  for b in select * from private.bookings where state in ('new','up') and at>now() and ((tutor=a and (o is null or student=o)) or (student=a and (o is null or tutor=o))) for update loop
    update private.bookings set state='off' where id=b.id; perform private.refund(b);
  end loop;
end $$;

/* null = no limit, otherwise how many messages are left before a class is booked */
create function private.msgs_left(a uuid,o uuid) returns int language sql stable set search_path='' as $$
  select case when exists(select 1 from private.bookings where state in ('up','done') and ((tutor=a and student=o) or (tutor=o and student=a))) then null
  else greatest(0,3-(select count(*) from private.messages where sender=a and recipient=o))::int end $$;

/* ---- what the website can call ---- */
create function public.my_state() returns jsonb language plpgsql security definer set search_path='' as $$
declare v uuid := auth.uid(); p private.profiles;
begin
  if v is null then raise exception 'Please log in first.'; end if;
  select * into p from private.profiles where id=v;
  if p.id is null then return jsonb_build_object('me',null); end if;
  v := private.me(); perform private.settle(v);
  return jsonb_build_object(
   'me',jsonb_build_object('id',p.id,'name',p.name,'cls',p.cls,'look',p.look,'id_checked',p.id_checked,'admin',exists(select 1 from private.admins where user_id=v)),
   'listing',(select to_jsonb(l)-'user_id'-'updated_at' from private.listings l where user_id=v),
   'balance',private.balance(v),
   'ledger',(select coalesce(jsonb_agg(jsonb_build_object('t',private.ms(created_at),'amt',amt,'what',what) order by id desc),'[]') from (select * from private.ledger where user_id=v order by id desc limit 100) x),
   'bookings',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'tid',b.tutor,'name',t.name,'subj',b.subj,'topic',b.topic,'fmt',b.fmt,'pay',b.pay,'amt',b.amt,'at',private.ms(b.at),'state',b.state,'link',b.link,'stars',b.stars) order by b.at),'[]') from private.bookings b join private.profiles t on t.id=b.tutor where b.student=v),
   'requests',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'sid',b.student,'name',coalesce(s.name,'Former student'),'subj',b.subj,'topic',b.topic,'fmt',b.fmt,'pay',b.pay,'amt',b.amt,'at',private.ms(b.at),'state',b.state,'link',b.link,'stars',b.stars) order by b.at),'[]') from private.bookings b left join private.profiles s on s.id=b.student where b.tutor=v),
   'chats',(select coalesce(jsonb_object_agg(o.id,jsonb_build_object('name',o.name,'cls',o.cls,'left',private.msgs_left(v,o.id),
      'teach',exists(select 1 from private.bookings where tutor=v and student=o.id) or (not exists(select 1 from private.bookings where tutor=o.id and student=v) and (select sender=o.id from private.messages m where (m.sender=v and m.recipient=o.id) or (m.sender=o.id and m.recipient=v) order by m.id limit 1)),
      'subj',coalesce((select b.subj from private.bookings b where (b.tutor=v and b.student=o.id) or (b.tutor=o.id and b.student=v) order by b.created_at desc limit 1),(select subj from private.listings where user_id=o.id),''),
      'unread',(select count(*) from private.messages m where m.sender=o.id and m.recipient=v and m.read_at is null),
      'msgs',(select jsonb_agg(jsonb_build_object('id',m.id,'me',m.sender=v,'x',m.body,'link',m.link,'t',private.ms(m.created_at)) order by m.id) from (select * from private.messages m where (m.sender=v and m.recipient=o.id) or (m.sender=o.id and m.recipient=v) order by m.id desc limit 60) m))),'{}')
      from private.profiles o where o.id in (select sender from private.messages where recipient=v union select recipient from private.messages where sender=v) and not private.is_blocked(v,o.id)),
   'blocked',(select coalesce(jsonb_object_agg(o.id,o.name),'{}') from private.blocks k join private.profiles o on o.id=k.blocked where k.blocker=v));
end $$;

create function public.tutors() returns jsonb language plpgsql security definer set search_path='' as $$
declare v uuid := private.me();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'year',p.cls,'look',p.look,'id_checked',p.id_checked,
    'subj',l.subj,'topics',l.topics,'bio',l.bio,'langs',l.langs,'cov',l.cov,'av',l.av,'one',l.one,'grp',l.grp,'p_one',l.p_one,'p_grp',l.p_grp,'credit',l.credit,
    'earned',(select coalesce(sum(amt),0) from private.ledger g where g.user_id=p.id and g.kind='teach'),
    'classes',(select count(*) from private.bookings b where b.tutor=p.id and b.state='done' and b.pay='credit'),
    'stamp',exists(select 1 from private.bookings b where b.tutor=p.id and b.state='done' and b.pay='credit' and b.stars>=4),
    'avg',(select round(avg(stars),1) from private.bookings b where b.tutor=p.id and b.stars is not null),
    'count',(select count(*) from private.bookings b where b.tutor=p.id and b.stars is not null),
    'reviews',(select coalesce(jsonb_agg(jsonb_build_array(r.stars,r.review,r.name)),'[]') from (select b.stars,coalesce(b.review,'') review,coalesce(s.name,'Former student') name from private.bookings b left join private.profiles s on s.id=b.student where b.tutor=p.id and b.stars is not null order by b.at desc limit 30) r),
    'busy',(select coalesce(jsonb_agg(private.ms(b.at)),'[]') from private.bookings b where (b.tutor=p.id or b.student=p.id) and b.state='up' and b.at>now()),
    'busyg',(select coalesce(jsonb_agg(private.ms(b.at)),'[]') from private.bookings b where ((b.tutor=p.id and b.fmt='one') or b.student=p.id) and b.state='up' and b.at>now())
  )),'[]') from private.listings l join private.profiles p on p.id=l.user_id where not p.suspended and not private.is_blocked(v,p.id));
end $$;

create function public.save_profile(p_name text,p_cls text,p_look int,p_ok boolean) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := auth.uid(); n text := split_part(btrim(coalesce(p_name,'')),' ',1); mail text; k text;
begin
  select lower(email) into mail from auth.users where id=v and email_confirmed_at is not null;
  if mail is null then raise exception 'Please confirm your email first.'; end if;
  if n='' or length(n)>30 or n ~ '[0-9@<>/\\"]' then raise exception 'Enter your first name, without numbers or symbols.'; end if;
  perform private.check_text(n);
  if p_cls is null or p_cls not in ('Class 9','Class 10','Class 11','Class 12','College, 1st year','College, 2nd year','College, 3rd year or later') then raise exception 'Choose what you are studying now.'; end if;
  if exists(select 1 from private.profiles where id=v) then
    perform private.me(); update private.profiles set name=n,cls=p_cls,look=least(greatest(coalesce(p_look,0),0),7) where id=v; return;
  end if;
  if p_ok is not true then raise exception 'Tick both boxes to join. PeerUp is only for students.'; end if;
  insert into private.profiles(id,name,cls,look) values(v,n,p_cls,least(greatest(coalesce(p_look,0),0),7));
  k := encode(sha256(convert_to(mail,'UTF8')),'hex');
  insert into private.welcomed(h) values(k) on conflict do nothing;
  if found then insert into private.ledger(user_id,amt,kind,what) values(v,1,'join','Free trial class credit'); end if;
end $$;

create function public.save_listing(j jsonb) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); s text := btrim(coalesce(j->>'subj','')); t text := btrim(coalesce(j->>'topics','')); b text := btrim(coalesce(j->>'bio','')); a jsonb; l jsonb; c jsonb; o boolean := coalesce((j->>'one')::boolean,false); g boolean := coalesce((j->>'grp')::boolean,false); po int; pg int; cd boolean := coalesce((j->>'credit')::boolean,false);
begin
  if s='' or length(s)>24 or length(t)>70 or length(b)>300 then raise exception 'Add a subject and keep your text short.'; end if;
  perform private.check_text(s||' . '||t||' . '||b);
  if not o and not g then raise exception 'Choose at least one session type.'; end if;
  if o and coalesce(j->>'p_one','') ~ '^\d{1,5}$' then po := (j->>'p_one')::int; end if;
  if g and coalesce(j->>'p_grp','') ~ '^\d{1,5}$' then pg := (j->>'p_grp')::int; end if;
  if (o and coalesce(po,0) not between 1 and 10000) or (g and coalesce(pg,0) not between 1 and 10000) then raise exception 'Add a price an hour for each session type, from 1 to 10,000 rupees, without paise.'; end if;
  select coalesce(jsonb_agg(distinct x),'[]') into l from jsonb_array_elements_text(j->'langs') x where x in ('English','Hindi','Telugu','Tamil','Kannada','Malayalam','Marathi','Bengali','Gujarati','Punjabi','Urdu');
  if l='[]' then raise exception 'Choose at least one language you teach in.'; end if;
  select coalesce(jsonb_agg(x),'[]') into c from (select x from jsonb_array_elements_text(coalesce(j->'cov','[]')) x where length(x)<=90 limit 150) q;
  perform private.check_text((select string_agg(x,' . ') from jsonb_array_elements_text(c) x));
  select coalesce(jsonb_object_agg(q.k,q.h),'{}') into a from (select e.key k,jsonb_agg(distinct h::int) h from jsonb_each(j->'av') e, jsonb_array_elements_text(e.value) h where e.key in ('0','1','2','3','4','5','6') and h in ('9','14','17','19') group by e.key) q;
  if a='{}' then raise exception 'Choose at least one time you are free.'; end if;
  insert into private.listings(user_id,subj,topics,bio,langs,cov,av,one,grp,p_one,p_grp,credit) values(v,s,t,b,l,c,a,o,g,po,pg,cd)
  on conflict(user_id) do update set subj=s,topics=t,bio=b,langs=l,cov=c,av=a,one=o,grp=g,p_one=po,p_grp=pg,credit=cd,updated_at=now();
end $$;

create function public.remove_listing() returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); b private.bookings;
begin
  delete from private.listings where user_id=v;
  for b in select * from private.bookings where tutor=v and state='new' for update loop update private.bookings set state='no' where id=b.id; perform private.refund(b); end loop;
end $$;

create function public.book(p_tutor uuid,p_at bigint,p_fmt text,p_topic text,p_pay text,p_amt numeric) returns uuid language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); l private.listings; t timestamptz := to_timestamp(p_at/1000.0); loc timestamp := to_timestamp(p_at/1000.0) at time zone 'Asia/Kolkata'; cost numeric; nid uuid; tp text := left(btrim(coalesce(p_topic,'')),90);
begin
  perform 1 from private.profiles where id=v for update;
  select x.* into l from private.listings x join private.profiles p on p.id=x.user_id where x.user_id=p_tutor and not p.suspended;
  if l.user_id is null or p_tutor=v or private.is_blocked(v,p_tutor) then raise exception 'This tutor is not available.'; end if;
  if p_fmt is null or p_fmt not in ('one','group') or (p_fmt='one' and not l.one) or (p_fmt='group' and not l.grp) then raise exception 'This tutor does not offer that session type.'; end if;
  if t is null or t<=now() or t>now()+interval '8 days' or date_trunc('hour',loc)<>loc or not coalesce((l.av->(extract(dow from loc)::int::text)) @> to_jsonb(extract(hour from loc)::int),false) then raise exception 'That time is no longer free. Please pick another.'; end if;
  if tp<>'' and not (l.cov='[]' or l.cov ? tp) then raise exception 'This tutor does not list that topic.'; end if;
  perform private.check_text(tp);
  if exists(select 1 from private.bookings where at=t and ((student=v and state in ('new','up')) or (tutor=v and state='up'))) then raise exception 'You already have a class at that time.'; end if;
  if exists(select 1 from private.bookings where at=t and state='up' and ((tutor=p_tutor and (p_fmt='one' or fmt='one')) or student=p_tutor)) then raise exception 'That time was just taken. Please pick another.'; end if;
  if p_pay is null or p_pay not in ('money','credit') or (p_pay='credit' and not l.credit) then raise exception 'This tutor does not take credits.'; end if;
  if (select count(*) from private.bookings where student=v and state='new' and at>now())>=5 then raise exception 'You already have 5 requests waiting. Wait for an answer or cancel one.'; end if;
  if p_pay='money' then cost := case p_fmt when 'group' then l.p_grp else l.p_one end; else cost := case p_fmt when 'group' then 0.5 else 1 end; end if;
  if cost is null or p_amt is distinct from cost then raise exception 'The price has changed. Close this and open the tutor again.'; end if;
  if p_pay='credit' and private.balance(v)<cost then raise exception 'You do not have enough credits. Teach a class to earn one.'; end if;
  insert into private.bookings(tutor,student,subj,topic,fmt,pay,amt,at) values(p_tutor,v,l.subj,tp,p_fmt,p_pay,cost,t) returning id into nid;
  if p_pay='credit' then insert into private.ledger(user_id,amt,kind,what,booking) values(v,-cost,'book',l.subj||' class',nid); end if;
  return nid;
end $$;

create function public.answer(p_id uuid,p_yes boolean) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); b private.bookings;
begin
  perform 1 from private.profiles where id=v for update;
  select * into b from private.bookings where id=p_id and tutor=v and state='new' for update;
  if b.id is null then raise exception 'This request is no longer open.'; end if;
  if p_yes is not true then update private.bookings set state='no' where id=b.id; perform private.refund(b); return; end if;
  if b.at<=now() then raise exception 'That time has already passed.'; end if;
  if exists(select 1 from private.bookings where at=b.at and state='up' and ((tutor=v and (b.fmt='one' or fmt='one')) or student=v or student=b.student or tutor=b.student)) then raise exception 'One of you already has a class at that time.'; end if;
  if (select count(*) from private.bookings where at=b.at and state='up' and tutor=v)>=6 then raise exception 'This group is full.'; end if;
  update private.bookings set state='up' where id=b.id;
end $$;

create function public.cancel(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); b private.bookings;
begin
  select * into b from private.bookings where id=p_id and (student=v or (tutor=v and state='up')) and state in ('new','up') for update;
  if b.id is null then raise exception 'This class can no longer be cancelled.'; end if;
  if b.at<=now() then raise exception 'This class has already started.'; end if;
  update private.bookings set state='off' where id=b.id; perform private.refund(b);
end $$;

create function public.finish(p_id uuid,p_happened boolean) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); b private.bookings;
begin
  select * into b from private.bookings where id=p_id and student=v and state='up' for update;
  if b.id is null then raise exception 'This class is already closed.'; end if;
  if b.at>now() then raise exception 'You can do this after the class starts.'; end if;
  if p_happened is true then update private.bookings set state='done' where id=b.id; perform private.pay(b);
  else update private.bookings set state='off' where id=b.id; perform private.refund(b);
    insert into private.reports(reporter,reported,reporter_name,reported_name,reason) select v,b.tutor,(select name from private.profiles where id=v),(select name from private.profiles where id=b.tutor),'Class did not happen';
  end if;
end $$;

create function public.review(p_id uuid,p_stars int,p_text text) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); x text := btrim(coalesce(p_text,''));
begin
  if p_stars is null or p_stars not between 1 and 5 or length(x)>240 then raise exception 'Choose 1 to 5 stars and keep the review short.'; end if;
  perform private.check_text(x);
  update private.bookings set stars=p_stars,review=x where id=p_id and student=v and state='done' and stars is null;
  if not found then raise exception 'You can review a finished class once.'; end if;
end $$;

create function public.send(p_to uuid,p_body text) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); x text := btrim(coalesce(p_body,'')); b private.bookings; n int;
begin
  perform 1 from private.profiles where id=v for update;
  if x='' or length(x)>500 then raise exception 'Write a message of up to 500 letters.'; end if;
  if p_to is null or p_to=v or private.is_blocked(v,p_to) or not exists(select 1 from private.profiles where id=p_to and not suspended) then raise exception 'You cannot message this person.'; end if;
  if not exists(select 1 from private.listings where user_id=p_to)
     and not exists(select 1 from private.messages where sender=p_to and recipient=v)
     and not exists(select 1 from private.bookings where (tutor=v and student=p_to) or (tutor=p_to and student=v)) then raise exception 'You cannot message this person.'; end if;
  n := private.msgs_left(v,p_to);
  if n=0 then raise exception 'Book a class to keep chatting.'; end if;
  if (select count(*) from private.messages where sender=v and created_at>now()-interval '1 minute')>=20 then raise exception 'You are sending messages too fast. Wait a minute.'; end if;
  select * into b from private.bookings where tutor=v and student=p_to and state='up' and at>now()-interval '2 hours' order by at limit 1 for update;
  if b.id is not null and x ~ '^https://(meet\.google\.com|([a-z0-9-]+\.)*zoom\.us|teams\.microsoft\.com|teams\.live\.com)/[^\s<>"''\\]+$' then
    update private.bookings set link=x where id=b.id;
    insert into private.messages(sender,recipient,body,link) values(v,p_to,'Here is the link for our class.',x); return;
  end if;
  if b.id is not null and x ~* '^https?:' then raise exception 'Class links must be from Google Meet, Zoom or Microsoft Teams, with nothing else in the message.'; end if;
  perform private.check_text(x);
  insert into private.messages(sender,recipient,body) values(v,p_to,x);
end $$;

create function public.seen(p_from uuid) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); begin update private.messages set read_at=now() where recipient=v and sender=p_from and read_at is null; end $$;

create function public.block_person(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me();
begin
  if p_id=v or not exists(select 1 from private.profiles where id=p_id) then raise exception 'That person was not found.'; end if;
  insert into private.blocks values(v,p_id) on conflict do nothing; perform private.drop_between(v,p_id);
end $$;
create function public.unblock_person(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me(); begin delete from private.blocks where blocker=v and blocked=p_id; end $$;

create function public.report_person(p_id uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.me();
begin
  if p_id=v or not exists(select 1 from private.profiles where id=p_id) then raise exception 'That person was not found.'; end if;
  if p_reason is null or p_reason not in ('Bullying or insults','Asking for personal details','Sexual or unsafe messages','Not really a student','Payment problem or scam','Something else') then raise exception 'Choose what happened.'; end if;
  if (select count(*) from private.reports where reporter=v and created_at>now()-interval '1 day')>=20 then raise exception 'You have sent many reports today. Block this person instead.'; end if;
  insert into private.reports(reporter,reported,reporter_name,reported_name,reason,chat)
  select v,p_id,(select name from private.profiles where id=v),(select name from private.profiles where id=p_id),p_reason,
    (select coalesce(jsonb_agg(jsonb_build_object('from',case when m.sender=v then 'reporter' else 'reported' end,'x',m.body,'t',private.ms(m.created_at)) order by m.id),'[]') from (select * from private.messages m where (m.sender=v and m.recipient=p_id) or (m.sender=p_id and m.recipient=v) order by m.id desc limit 30) m);
end $$;

create function public.delete_account() returns void language plpgsql security definer set search_path='' as $$
declare v uuid := auth.uid(); b private.bookings;
begin
  if v is null then raise exception 'Please log in first.'; end if;
  if exists(select 1 from private.profiles where id=v and suspended) then raise exception 'Your account is paused after a safety report.'; end if;
  perform private.drop_between(v,null);
  for b in select * from private.bookings where student=v and state='up' for update loop update private.bookings set state='done' where id=b.id; perform private.pay(b); end loop;
  for b in select * from private.bookings where tutor=v and state='up' for update loop update private.bookings set state='off' where id=b.id; perform private.refund(b); end loop;
  delete from auth.users where id=v;
end $$;

create function private.admin() returns uuid language plpgsql stable set search_path='' as $$
declare v uuid := private.me(); begin if not exists(select 1 from private.admins where user_id=v) then raise exception 'Not allowed.'; end if; return v; end $$;
create function public.admin_reports() returns jsonb language plpgsql security definer set search_path='' as $$
begin perform private.admin();
  return (select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'by',r.reporter_name,'who',r.reported_name,'uid',r.reported,'paused',coalesce(p.suspended,false),'reason',r.reason,'chat',r.chat,'resolved',r.resolved,'t',private.ms(r.created_at)) order by r.resolved,r.id desc),'[]') from (select * from private.reports order by resolved,id desc limit 200) r left join private.profiles p on p.id=r.reported);
end $$;
create function public.admin_resolve(p_id bigint) returns void language plpgsql security definer set search_path='' as $$
begin perform private.admin(); update private.reports set resolved=true where id=p_id; end $$;
create function public.admin_pause(p_id uuid,p_on boolean) returns void language plpgsql security definer set search_path='' as $$
declare v uuid := private.admin();
begin
  if p_id=v then raise exception 'You cannot pause yourself.'; end if;
  update private.profiles set suspended=(p_on is true) where id=p_id;
  if p_on then perform private.drop_between(p_id,null); end if;
end $$;

revoke all on all functions in schema private from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['my_state()','tutors()','save_profile(text,text,int,boolean)','save_listing(jsonb)','remove_listing()','book(uuid,bigint,text,text,text,numeric)','answer(uuid,boolean)','cancel(uuid)','finish(uuid,boolean)','review(uuid,int,text)','send(uuid,text)','seen(uuid)','block_person(uuid)','unblock_person(uuid)','report_person(uuid,text)','delete_account()','admin_reports()','admin_resolve(bigint)','admin_pause(uuid,boolean)'] loop
    execute 'revoke all on function public.'||f||' from public, anon'; execute 'grant execute on function public.'||f||' to authenticated';
  end loop; end $$;
