# MBWAY.PRO — First administrator bootstrap

The application intentionally has no hard-coded administrator email and no public self-promotion flow.

## Procedure

1. Register the founder/operator through the normal MBWAY.PRO registration flow.
2. Confirm the email address in Supabase Auth.
3. In the Supabase SQL Editor, identify the exact Auth user:
   ```sql
   select id, email, email_confirmed_at
   from auth.users
   where lower(email) = lower('THE_CONFIRMED_ADMIN_EMAIL');
   ```
4. Verify the returned email and confirmation timestamp. Copy the exact UUID.
5. Grant the initial role:
   ```sql
   insert into public.admin_members (user_id, role)
   values ('THE_VERIFIED_AUTH_USER_UUID', 'SUPER_ADMIN')
   on conflict (user_id) do update set role = excluded.role;
   ```
6. Sign out and sign in again, then open `/admin`.

Do not run the insert for an unverified or unconfirmed identity. Do not use a company email-domain allowlist as an administrator authorization mechanism.

## Roles

- `SUPER_ADMIN`: full platform administration.
- `PROVIDER_ADMIN`: provider connections and routing administration (future UI).
- `FINANCE_ADMIN`: finance and payment review.
- `OPERATIONS_ADMIN`: merchant review and activation.
- `SUPPORT`: support access (read-only surfaces to be added).

The current protected RPCs check membership in `admin_members`. Role-specific permission scopes will be enforced as additional admin operations are implemented.
