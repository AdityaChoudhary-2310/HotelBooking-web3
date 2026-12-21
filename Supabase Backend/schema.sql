-- 1. User profiles (links Supabase Auth login to role + MetaMask wallet)
create table profiles (
  id uuid references auth.users on delete cascade primary key,
  email text,
  full_name text,
  role text check (role in ('guest', 'staff')) not null default 'guest',
  wallet_address text unique,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- 2. Room details (matches the roomId you create in HotelBooking.sol)
create table rooms (
  room_id bigint primary key,          -- MUST match the roomId in Solidity
  title text not null,
  room_type text not null,             -- e.g., 'Deluxe', 'Suite', 'Single'
  description text,
  capacity int not null,
  price_eth numeric not null,          -- mirror for quick filtering/display
  amenities text[] default '{}',       -- e.g., ARRAY['WiFi', 'AC', 'Breakfast']
  photo_urls text[] default '{}',      -- URLs from Supabase Storage
  is_active boolean default true,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- 3. Optional booking cache (makes Search/Dashboard fast without spamming RPC calls)
create table bookings_cache (
  ticket_id bigint primary key,        -- MUST match ticketId from Solidity
  room_id bigint references rooms(room_id),
  guest_wallet text not null,
  check_in_day bigint not null,
  check_out_day bigint not null,
  guest_count int default 1,
  total_paid_eth numeric not null,
  status text default 'Booked',        -- 'Booked', 'CheckedIn', 'CheckedOut', 'Cancelled', 'NoShow'
  tx_hash text,
  created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- Enable RLS
alter table profiles enable row level security;
alter table rooms enable row level security;
alter table bookings_cache enable row level security;

-- Profiles: users can read/insert/update their own profile
create policy "Users can view own profile" on profiles for select using (auth.uid() = id);
create policy "Users can insert own profile" on profiles for insert with check (auth.uid() = id);
create policy "Users can update own profile" on profiles for update using (auth.uid() = id);

-- Rooms: anyone can browse rooms; staff can add/update
create policy "Anyone can view rooms" on rooms for select using (true);
create policy "Authenticated can insert rooms" on rooms for insert with check (auth.role() = 'authenticated');
create policy "Authenticated can update rooms" on rooms for update using (auth.role() = 'authenticated');

-- Bookings cache: anyone can read for availability/verification; authenticated users can write
create policy "Anyone can view bookings_cache" on bookings_cache for select using (true);
create policy "Authenticated can insert bookings_cache" on bookings_cache for insert with check (auth.role() = 'authenticated');
create policy "Authenticated can update bookings_cache" on bookings_cache for update using (auth.role() = 'authenticated');
