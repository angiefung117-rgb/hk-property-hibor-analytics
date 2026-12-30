from pathlib import Path
import sqlite3
import pandas as pd

PROCESSED_DIR = Path("data/processed")
DB_PATH = PROCESSED_DIR / "hk_property.db"
SQL_PATH = Path("sql/04_analytical_views.sql")

TABLES = [
    "hibor_monthly",
    "rvd_price_index",
    "rvd_rental_index",
    "rvd_yields",
]


def build_database() -> None:
    with sqlite3.connect(DB_PATH) as conn:
        for table in TABLES:
            csv_path = PROCESSED_DIR / f"{table}.csv"
            df = pd.read_csv(csv_path)
            df.to_sql(table, conn, if_exists="replace", index=False)
            print(f"Loaded table '{table}': {len(df)} rows")

        sql_script = SQL_PATH.read_text(encoding="utf-8")
        conn.executescript(sql_script)

        master = pd.read_sql_query("SELECT * FROM vw_property_hibor_master", conn)
        master_path = PROCESSED_DIR / "master_analytical.csv"
        master.to_csv(master_path, index=False)

        print("\n--- Master Analytical View Summary ---")
        print(f"Total rows: {len(master)}")
        print(f"Date range: {master['year_month'].min()} to {master['year_month'].max()}")
        print(f"Flat classes: {sorted(master['flat_class'].unique().tolist())}")
        print(f"Saved: {master_path}")


if __name__ == "__main__":
    build_database()