from pathlib import Path
import requests
import pandas as pd

API_URL = (
    "https://api.hkma.gov.hk/public/market-data-and-statistics/"
    "monthly-statistical-bulletin/er-ir/hk-interbank-ir-daily"
)
START_DATE = "2015-01-01"

RAW_DIR = Path("data/raw")
PROCESSED_DIR = Path("data/processed")
RAW_DIR.mkdir(parents=True, exist_ok=True)
PROCESSED_DIR.mkdir(parents=True, exist_ok=True)


def fetch_hibor_daily(start_date: str = START_DATE) -> pd.DataFrame:
    records = []
    offset = 0

    while True:
        params = {"segment": "hibor.fixing", "pagesize": 100, "offset": offset}
        resp = requests.get(API_URL, params=params, timeout=20)
        resp.raise_for_status()
        batch = resp.json().get("result", {}).get("records", [])

        if not batch:
            break

        records.extend(batch)
        oldest_in_batch = min(r["end_of_day"] for r in batch if r.get("end_of_day"))
        if oldest_in_batch < start_date:
            break

        offset += len(batch)

    df = pd.DataFrame(records)
    df.to_csv(RAW_DIR / "hibor_daily_raw.csv", index=False)
    return df


def aggregate_monthly(df: pd.DataFrame) -> pd.DataFrame:
    df = df.copy()
    df["end_of_day"] = pd.to_datetime(df["end_of_day"], errors="coerce")
    df = df[df["end_of_day"] >= START_DATE].sort_values("end_of_day")

    rate_cols = ["ir_overnight", "ir_1m", "ir_3m", "ir_12m"]
    for col in rate_cols:
        df[col] = pd.to_numeric(df[col], errors="coerce")

    df["year_month"] = df["end_of_day"].dt.to_period("M").astype(str)

    monthly = (
        df.groupby("year_month", as_index=False)
        .agg(
            hibor_1m_avg=("ir_1m", "mean"),
            hibor_1m_eom=("ir_1m", "last"),
            hibor_1m_sd=("ir_1m", "std"),
            hibor_3m_avg=("ir_3m", "mean"),
            trading_days=("ir_1m", "count"),
        )
    )

    for col in ["hibor_1m_avg", "hibor_1m_eom", "hibor_1m_sd", "hibor_3m_avg"]:
        monthly[col] = monthly[col].round(4)

    # Data QA check
    low_days = monthly[monthly["trading_days"] < 18]
    print(f"Monthly rows created: {len(monthly)} ({monthly['year_month'].min()} to {monthly['year_month'].max()})")
    print(f"Months with < 18 trading days (usually current incomplete month or holidays): {len(low_days)}")
    if not low_days.empty:
        print(low_days[["year_month", "trading_days"]].to_string(index=False))

    return monthly


if __name__ == "__main__":
    raw_df = fetch_hibor_daily()
    monthly_df = aggregate_monthly(raw_df)
    out_path = PROCESSED_DIR / "hibor_monthly.csv"
    monthly_df.to_csv(out_path, index=False)
    print(f"Saved: {out_path}")