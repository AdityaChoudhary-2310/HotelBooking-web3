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