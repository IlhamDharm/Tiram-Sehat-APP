"""Idempotent script to seed 5 dummy Pengelola and 20 dummy Petani accounts."""
from __future__ import annotations

import asyncio
import random
import sys
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

if sys.platform == "win32":
    asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())

import psycopg
from psycopg.rows import dict_row

from app.core.config import settings
from app.core.security import hash_pin
from app.modules.admin import repository as admin_repo

DUMMY_MANAGERS = [
    ("Budi Santoso", "085100100001", "budi.santoso@tiramsehat.id", "KD-01", "Kumbung Margomulyo Utara"),
    ("Siti Aminah", "085100100002", "siti.aminah@tiramsehat.id", "KD-02", "Kumbung Margomulyo Selatan"),
    ("Hendra Wijaya", "085100100003", "hendra.wijaya@tiramsehat.id", "KD-03", "Kumbung Sumber Sari"),
    ("Dewi Lestari", "085100100004", "dewi.lestari@tiramsehat.id", "KD-04", "Kumbung Mekar Jaya"),
    ("Agus Pratama", "085100100005", "agus.pratama@tiramsehat.id", "KD-05", "Kumbung Tani Mandiri"),
]

DUMMY_FARMERS = [
    ("Ahmad Fauzi", "085200200001"),
    ("Bagus Setiawan", "085200200002"),
    ("Cahyo Nugroho", "085200200003"),
    ("Dian Permata", "085200200004"),
    ("Eko Prasetyo", "085200200005"),
    ("Fitri Handayani", "085200200006"),
    ("Galih Saputra", "085200200007"),
    ("Hadi Kusuma", "085200200008"),
    ("Indah Wahyuni", "085200200009"),
    ("Joko Susilo", "085200200010"),
    ("Kartika Sari", "085200200011"),
    ("Lukman Hakim", "085200200012"),
    ("Mawar Melati", "085200200013"),
    ("Nanda Kurniawan", "085200200014"),
    ("Oki Ramadhan", "085200200015"),
    ("Putri Rahayu", "085200200016"),
    ("Rizky Maulana", "085200200017"),
    ("Sri Rahmawati", "085200200018"),
    ("Teguh Widodo", "085200200019"),
    ("Wahyu Hidayat", "085200200020"),
]


async def seed() -> None:
    conninfo = settings.DATABASE_URL or settings.DATABASE_URL_POOLED or settings.NEON_DATABASE_URL
    if not conninfo:
        raise RuntimeError("DATABASE_URL belum dikonfigurasi di backend/.env")

    pin_hash = hash_pin("123456")
    rng = random.Random()
    mgr_created = 0
    frm_created = 0

    async with await psycopg.AsyncConnection.connect(conninfo, row_factory=dict_row) as conn:
        async with conn.transaction():
            seeded_manager_ids: list[str] = []

            for name, phone, email, k_code, k_name in DUMMY_MANAGERS:
                cur = await conn.execute(
                    "SELECT id::text AS id FROM users WHERE phone = %(phone)s OR LOWER(email) = LOWER(%(email)s) LIMIT 1",
                    {"phone": phone, "email": email},
                )
                existing = await cur.fetchone()
                if existing:
                    seeded_manager_ids.append(str(existing["id"]))
                    continue

                k_cur = await conn.execute(
                    "SELECT 1 FROM kumbungs WHERE UPPER(code) = UPPER(%(code)s) LIMIT 1",
                    {"code": k_code},
                )
                initial_kumbung = (
                    None
                    if await k_cur.fetchone()
                    else {"code": k_code, "name": k_name, "address": "Desa Margomulyo"}
                )
                created = await admin_repo.create_manager(
                    conn,
                    name=name,
                    phone=phone,
                    email=email,
                    pin_hash=pin_hash,
                    initial_kumbung=initial_kumbung,
                )
                seeded_manager_ids.append(str(created["id"]))
                mgr_created += 1

            # Also include all active officers so random assignment covers available managers
            all_mgr_cur = await conn.execute(
                "SELECT id::text AS id FROM users WHERE role = 'officer' AND is_active = TRUE"
            )
            pool_manager_ids = [str(r["id"]) for r in await all_mgr_cur.fetchall()] or seeded_manager_ids

            for name, phone in DUMMY_FARMERS:
                cur = await conn.execute(
                    "SELECT id::text AS id FROM users WHERE phone = %(phone)s LIMIT 1",
                    {"phone": phone},
                )
                if await cur.fetchone():
                    continue

                k_pick = 2 if len(pool_manager_ids) >= 2 and rng.random() < 0.25 else 1
                chosen_mgrs = rng.sample(pool_manager_ids, k=k_pick)
                await admin_repo.create_farmer(
                    conn,
                    name=name,
                    phone=phone,
                    pin_hash=pin_hash,
                    manager_ids=chosen_mgrs,
                )
                frm_created += 1

    print(f"Selesai seed dummy: +{mgr_created} pengelola, +{frm_created} petani (PIN default: 123456).")


if __name__ == "__main__":
    asyncio.run(seed())
