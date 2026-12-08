"""Idempotent CLI script to bootstrap or update an Administrator (`admin`) account."""
from __future__ import annotations

import argparse
import getpass
import os
import sys
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import psycopg
from psycopg.rows import dict_row

from app.core.config import settings
from app.core.security import hash_pin
from app.modules.admin.service import normalize_email, normalize_phone


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Buat atau perbarui akun Administrator TiramSehat secara idempotent."
    )
    parser.add_argument(
        "--name",
        default=os.getenv("ADMIN_INIT_NAME", ""),
        help="Nama lengkap administrator (atau env ADMIN_INIT_NAME)",
    )
    parser.add_argument(
        "--phone",
        default=os.getenv("ADMIN_INIT_PHONE", ""),
        help="Nomor WhatsApp administrator (atau env ADMIN_INIT_PHONE)",
    )
    parser.add_argument(
        "--email",
        default=os.getenv("ADMIN_INIT_EMAIL", ""),
        help="Email administrator opsional (atau env ADMIN_INIT_EMAIL)",
    )
    parser.add_argument(
        "--pin",
        default=os.getenv("ADMIN_INIT_PIN", ""),
        help="Sandi/PIN administrator (min. 6 karakter; jika kosong akan diminta via prompt)",
    )
    parser.add_argument(
        "--promote",
        action="store_true",
        help="Izinkan promosi jika nomor HP/email sudah terdaftar dengan role lain",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    name = (args.name or "").strip()
    if len(name) < 2:
        print("Error: --name wajib diisi (minimal 2 karakter).", file=sys.stderr)
        return 1

    try:
        phone = normalize_phone(args.phone)
        email = normalize_email(args.email or None)
    except Exception as exc:
        print(f"Error validasi: {exc}", file=sys.stderr)
        return 1

    password = (args.pin or "").strip()
    if not password:
        password = getpass.getpass("Masukkan sandi/PIN Administrator (min. 6 karakter): ").strip()
    if len(password) < 6:
        print("Error: sandi/PIN administrator minimal 6 karakter.", file=sys.stderr)
        return 1

    conninfo = settings.DATABASE_URL or settings.DATABASE_URL_POOLED or settings.NEON_DATABASE_URL
    if not conninfo:
        print("Error: DATABASE_URL belum dikonfigurasi di .env atau environment.", file=sys.stderr)
        return 1

    pin_hash = hash_pin(password)

    with psycopg.connect(conninfo, row_factory=dict_row) as conn:
        with conn.transaction():
            cur = conn.execute(
                """
                SELECT id::text AS id, role, phone, email
                FROM users
                WHERE phone = %(phone)s
                   OR (%(email)s::text IS NOT NULL AND LOWER(email) = LOWER(%(email)s::text))
                LIMIT 1
                """,
                {"phone": phone, "email": email},
            )
            existing = cur.fetchone()

            if existing:
                if existing["role"] != "admin" and not args.promote:
                    print(
                        f"Error: akun dengan phone/email tersebut sudah terdaftar dengan role '{existing['role']}'. "
                        "Gunakan --promote jika memang ingin mempromosikannya menjadi admin.",
                        file=sys.stderr,
                    )
                    return 2

                conn.execute(
                    """
                    UPDATE users
                    SET name = %(name)s,
                        phone = %(phone)s,
                        email = %(email)s,
                        pin_hash = %(pin_hash)s,
                        role = 'admin',
                        is_active = TRUE,
                        updated_at = now()
                    WHERE id = %(uid)s::uuid
                    """,
                    {
                        "uid": existing["id"],
                        "name": name,
                        "phone": phone,
                        "email": email,
                        "pin_hash": pin_hash,
                    },
                )
                print(f"Akun Administrator diperbarui (id={existing['id']}, phone={phone}, email={email or '-'}).")
                return 0

            insert_cur = conn.execute(
                """
                INSERT INTO users (name, phone, email, pin_hash, role, is_active)
                VALUES (%(name)s, %(phone)s, %(email)s, %(pin_hash)s, 'admin', TRUE)
                RETURNING id::text AS id
                """,
                {
                    "name": name,
                    "phone": phone,
                    "email": email,
                    "pin_hash": pin_hash,
                },
            )
            created = insert_cur.fetchone()
            assert created is not None
            print(f"Akun Administrator baru dibuat (id={created['id']}, phone={phone}, email={email or '-'}).")
            return 0


if __name__ == "__main__":
    raise SystemExit(main())
