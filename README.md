# 372 - Database Course Project

## Tech Stack

| Layer     | Technology               |
|-----------|--------------------------|
| Frontend  | React + Vite + Chakra UI v3 |
| Backend   | FastAPI (Python)         |
| Database  | PostgreSQL via Supabase  |
| DB UI     | pgAdmin4                 |

## Project Structure

```
372/
├── frontend/      # React + Vite + Chakra UI v3
├── backend/       # FastAPI
├── database/      # SQL schema, migrations, seed data
└── README.md
```

---

## Getting Started

### Prerequisites
- Node.js 18+
- Python 3.11+
- pgAdmin4 (optional, for DB inspection)
- Git

---

## 1. Database Setup (Supabase — Shared for all team members)

The database is hosted on **Supabase** so all team members connect to the same PostgreSQL instance.

1. One team member creates a free project at [supabase.com](https://supabase.com)
2. Go to **Project Settings > Database** and copy the connection string
3. Share the `.env` values with your team **securely** (e.g., via WhatsApp/Discord — never commit to Git)
4. Apply the schema by running the SQL files in pgAdmin4 or Supabase SQL Editor

### Connecting pgAdmin4 to Supabase

In pgAdmin4: **Add New Server**
- **Host**: `db.<your-project-ref>.supabase.co`
- **Port**: `5432`
- **Database**: `postgres`
- **Username**: `postgres`
- **Password**: (from Supabase dashboard)

---

## 2. Backend Setup

```bash
cd backend
python -m venv venv

# Windows
venv\Scripts\activate

# macOS/Linux
source venv/bin/activate

pip install -r requirements.txt

# Copy and fill in your .env file
cp .env.example .env

uvicorn main:app --reload
```

API docs available at: http://localhost:8000/docs

---

## 3. Frontend Setup

```bash
cd frontend
npm install
npm run dev
```

App runs at: http://localhost:5173

---

## Environment Variables

Each team member needs a `backend/.env` file (never commit this!):

```env
DATABASE_URL=postgresql://postgres:<password>@db.<ref>.supabase.co:5432/postgres
SECRET_KEY=your-secret-key-here
ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=30
```

---

## Git Workflow (Recommended)

```
main        -- stable, working code only
dev         -- integration branch
feat/xxx    -- individual feature branches
```

Always open a Pull Request to `dev`, never push directly to `main`.
