# Pengaturan keamanan Your Family

## Sebelum deploy

1. Buat projek Supabase dan jalankan `schema.sql` di SQL Editor.
2. Salin Project URL dan publishable/anon key ke environment Vercel:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY`
3. Atur keduanya untuk Production, Preview, dan Development, lalu deploy ulang.
4. Aktifkan konfirmasi email dan CAPTCHA di Supabase Auth. Batasi redirect URL ke domain Vercel sendiri.
5. Jangan pernah menambahkan `service_role`, password database, atau secret Supabase ke `VITE_*`, HTML, JavaScript browser, atau Git.
6. Di Vercel, gunakan folder ini sebagai root project. Build command `npm run build`, output directory `dist`.
7. Untuk uji lokal, salin `.env.example` menjadi `.env.local`, isi dua nilai publik dari Supabase, lalu jalankan `npm install` dan `npm run dev`.

Publishable/anon key memang terlihat di browser. Keamanan akses data berasal dari autentikasi Supabase dan kebijakan RLS dalam `schema.sql`, bukan dari menyembunyikan key tersebut.

## Perlindungan yang dipasang

- Password ditangani Supabase Auth; aplikasi tidak menyimpan atau membandingkan password sendiri.
- Data dipisahkan menurut keanggotaan keluarga dan diperiksa oleh PostgreSQL RLS.
- Anggota hanya dapat memperbarui profil akunnya sendiri; pemilik keluarga menghapus keanggotaan melalui RPC yang memvalidasi peran di database.
- Pembuatan keluarga dan penggunaan kode undangan dilakukan melalui fungsi database yang memerlukan sesi terautentikasi.
- Header CSP, HSTS, anti-clickjacking, MIME sniffing, dan referrer policy diatur di `vercel.json`.
- `.gitignore` mencegah file lain di folder Downloads dan file environment masuk ke Git secara tidak sengaja.

## Catatan penting

- Website lama menyimpan akun dan data di `localStorage`; data/password lama tidak diimpor otomatis. Minta setiap anggota membuat akun baru dan ganti password yang pernah dipakai di versi lama.
- Kode undangan adalah rahasia keluarga. Bagikan hanya kepada anggota keluarga.
- Jangan menganggap website 100% bebas serangan. Perbarui dependensi, aktifkan alert/log Supabase dan Vercel, lakukan backup berkala, dan tinjau perubahan kebijakan RLS sebelum rilis.
- Foto saat ini disimpan bersama data koleksi. Untuk penggunaan besar, pindahkan foto ke Supabase Storage privat dengan kebijakan bucket dan URL bertanda tangan.
- CSP masih mengizinkan inline script karena versi website memakai atribut `onclick`. Menghapus inline handler adalah langkah lanjutan untuk menghilangkan `unsafe-inline`.
