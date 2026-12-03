# 372 - Veritabanı Dersi Proje

## Teknoloji Yığını

| Katman     | Teknoloji                    |
|------------|------------------------------|
| Frontend   | React + Vite + Chakra UI v3  |
| Backend    | FastAPI (Python 3.12)        |
| Veritabanı | PostgreSQL (Supabase)        |
| DB Arayüzü | pgAdmin4                     |

## Klasör Yapısı

```
372/
├── frontend/    # React + Vite + Chakra UI v3
├── backend/     # FastAPI
├── database/    # SQL schema dosyaları
└── README.md
```

---

## Ön Gereksinimler (İlk Kurulum)

### Python 3.12

1. [python.org/downloads](https://www.python.org/downloads/)
2. **"Download Python 3.12.x"**
3. Kurulum sihirbazında **"Add python.exe to PATH"**
4. Kurulum bittikten sonra PowerShell'i yeniden aç ve doğrula:
   ```powershell
   py -3.12 --version
   # Python 3.12.x çıkmalı
   ```

### Node.js

1. [nodejs.org](https://nodejs.org)
2. **LTS** yazan sürümü indir
3. Kurulumu tamamla, PowerShell'i yeniden aç ve doğrula:
   ```powershell
   node --version   # v20.x.x gibi bir şey çıkmalı
   npm --version    # 10.x.x gibi bir şey çıkmalı
   ```

### Git & GitHub Desktop

[desktop.github.com](https://desktop.github.com) Şahsen güthub desktop kullanıyorum.

---

## 1. Veritabanı

Veritabanı **Supabase** üzerinde barındırılıyor, herkes aynı PostgreSQL instance'ına bağlanıyor.

### Tabloları görüntüleme

Tabloları görmek için pgAdmin4 gerekmez:
> [supabase.com](https://supabase.com) → Projeye gir → Sol menü → **Table Editor**

### pgAdmin4 ile bağlanma (opsiyonel)

Daha gelişmiş SQL sorguları için pgAdmin4 kullanmak istersen:

- **Host**: `aws-0-eu-west-2.pooler.supabase.com`
- **Port**: `5432`
- **Database**: `postgres`
- **Username**: `postgres.ymmdhmiujfwgluqniutd`
- **Password**: (ayrıca iletilecek)

### Migration'lar

Ortak veritabanında şema değişiklikleri `database/migrations/` altındaki dosyalarla yapılır
(`schema.sql` baştan çalıştırılmaz, tabloları siler). Dosyalar numara sırasıyla Supabase
**SQL Editor**'da çalıştırılır; tekrar çalıştırmak zararsızdır.

Güvenlik testi (rapor 5.4, migration 010'dan sonra): `database/rls_test.sql` SQL Editor'da
çalıştırılır. Müşteri, kurye ve admin rollerinin gözünden kontrolleri tablo olarak gösterir (hepsi
**GEÇTİ** olmalı) ve deneme verisini geri alır, veritabanında kayıt bırakmaz.

### Performans veritabanı (rapor 7.1)

Toplu veri ve indeks karşılaştırması **ortak veritabanında yapılmaz**. Ayrı, boş bir Supabase
projesi (ücretsiz plan yeterli, ~300 MB) açılır ve SQL Editor'da sırayla çalıştırılır:

1. `database/schema.sql`: boş projede tüm şemayı kurar (migration'lar zaten içinde)
2. `database/seed/toplu_veri.sql`: 250.000 sipariş, ~625.000 kalem, ~950.000 log üretir; sonda tablo
   boyutlarını gösterir. Sipariş tablosu boş değilse çalışmaz.
3. `database/performans.sql`: beş rapor sorgusunu indeksli/indekssiz ve iki aday indeksle ölçer;
   sonda karşılaştırma tablosunu gösterir (sonucu CSV olarak indirin). İndeksler sonunda eski haline döner.

SQL Editor zaman aşımı verirse aynı dosyalar `psql` ile çalıştırılır (bağlantı adresi:
Project Settings → Database). Uygulama bu projeye bağlanmaz; ortak veritabanında kalır.

---

## 2. Backend Kurulumu

### İlk kurulum

```powershell
cd backend
py -3.12 -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
```

Sonra `.env` dosyasını oluştur (sana ayrıca iletilecek içerik):
```powershell
# backend/ klasörüne .env dosyası oluştur
# İçeriği grup arkadaşından al, buraya yapıştır
```

### Her çalıştırmada

```powershell
cd backend
venv\Scripts\activate
uvicorn main:app --reload
```

✅ `http://localhost:8000/docs` adresinde API dokümantasyonu açılmalı.

---

## 3. Frontend Kurulumu

### İlk kurulum

```powershell
cd frontend
npm install
```

### Her çalıştırmada

```powershell
cd frontend
npm run dev
```

✅ `http://localhost:5173` adresinde uygulama açılmalı.

---

## Geliştirme Sırasında

Her geliştirme oturumunda **iki terminal** açık olmalı:

| Terminal 1 — Backend | Terminal 2 — Frontend |
|---|---|
| `cd backend` | `cd frontend` |
| `venv\Scripts\activate` | `npm run dev` |
| `uvicorn main:app --reload` | |

- Backend'de bir `.py` dosyası değişirse → otomatik yenilenir
- `.env` değişirse → `Ctrl+C` ile durdur, tekrar başlat
- Frontend'de değişiklik → tarayıcı otomatik yenilenir

---

## Sayfa Adresleri

| Sayfa | Adres |
|---|---|
| Login | http://localhost:5173/login |
| Kayıt | http://localhost:5173/register |
| Müşteri ana sayfası | http://localhost:5173/isletmeler |
| Kurye ana sayfası | http://localhost:5173/kurye/hazir |
| Admin ana sayfası | http://localhost:5173/admin/siparisler |
| API Docs | http://localhost:8000/docs |

Giriş yapınca kullanıcı rolüne göre kendi ana sayfasına yönlendirilir. Menüler `frontend/src/navigation.js` dosyasında tanımlıdır.
