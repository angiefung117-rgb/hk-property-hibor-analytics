from pathlib import Path
import pandas as pd

RAW_DIR = Path("data/raw")
PROCESSED_DIR = Path("data/processed")
PROCESSED_DIR.mkdir(parents=True, exist_ok=True)

# Exact column indices verified from RVD Monthly sheets (0-based)
BASE_CLASS_COLS = {
    "Class A": 8,
    "Class B": 11,
    "Class C": 14,
    "Class D": 17,
    "Class E": 20,
}

FILES_CONFIG = {
    "rvd_price_index": {
        "file": "private_domestic_price_indices.xls",
        "data_start_row": 10,
        "value_name": "price_index",
        "class_cols": {**BASE_CLASS_COLS, "All Classes": 29},
    },
    "rvd_rental_index": {
        "file": "private_domestic_rental_indices.xls",
        "data_start_row": 10,
        "value_name": "rental_index",
        "class_cols": {**BASE_CLASS_COLS, "All Classes": 29},
    },
    "rvd_yields": {
        "file": "private_property_market_yields.xls",
        "data_start_row": 9,
        "value_name": "market_yield",
        "class_cols": BASE_CLASS_COLS,
    },
}


def has_provisional_marker(df: pd.DataFrame, col_indices: list[int]) -> pd.Series:
    flag = pd.Series(False, index=df.index)
    for idx in col_indices:
        if 0 <= idx < df.shape[1]:
            flag |= df[idx].astype(str).str.contains(r"[\*@]", regex=True, na=False)
    return flag


def clean_rvd_file(name: str, cfg: dict) -> pd.DataFrame:
    path = RAW_DIR / cfg["file"]
    if not path.exists():
        raise FileNotFoundError(f"Missing raw file: {path}")

    # sheet_name=0 always selects the Monthly sheet across all 3 RVD files
    raw = pd.read_excel(path, sheet_name=0, header=None)
    data = raw.iloc[cfg["data_start_row"] :].copy()

    # Column 1 holds Year (forward-filled across Feb-Dec); Column 5 holds Month (1-12)
    year_str = data[1].astype(str).str.extract(r"\b((?:19|20)\d{2})\b")[0].ffill()
    month_str = (
        data[5]
        .astype(str)
        .str.strip()
        .str.extract(r"^(\d{1,2})(?:\.0)?\s*[*@#]?$")[0]
    )
    month_num = pd.to_numeric(month_str, errors="coerce")

    valid_date = year_str.notna() & month_num.between(1, 12)
    data = data.loc[valid_date].copy()
    year_str = year_str.loc[valid_date]
    month_num = month_num.loc[valid_date].astype(int)

    data["year_month"] = year_str + "-" + month_num.astype(str).str.zfill(2)

    # Check date columns (0..6) for row-level provisional markers (* or @)
    row_prov = has_provisional_marker(data, list(range(min(7, data.shape[1]))))

    records = []
    for flat_class, val_col in cfg["class_cols"].items():
        if val_col >= data.shape[1]:
            print(f"  [Warning] Column {val_col} ({flat_class}) not found in {path.name}; skipping.")
            continue

        cell_prov = has_provisional_marker(data, [val_col - 1, val_col, val_col + 1])
        cleaned_num = (
            data[val_col]
            .astype(str)
            .str.strip()
            .str.replace(r"[^0-9.\-]", "", regex=True)
        )
        values = pd.to_numeric(cleaned_num, errors="coerce")

        part = pd.DataFrame(
            {
                "year_month": data["year_month"],
                "flat_class": flat_class,
                cfg["value_name"]: values,
                "is_provisional": (row_prov | cell_prov).astype(int),
            }
        )
        records.append(part)

    long_df = (
        pd.concat(records, ignore_index=True)
        .dropna(subset=[cfg["value_name"]])
        .drop_duplicates(subset=["year_month", "flat_class"], keep="last")
        .sort_values(["flat_class", "year_month"])
    )

    # QA assertions
    assert long_df["year_month"].str.match(r"^\d{4}-\d{2}$").all(), f"Invalid year_month in {name}"
    assert (long_df[cfg["value_name"]] >= 0).all(), f"Negative values found in {name}"

    out_path = PROCESSED_DIR / f"{name}.csv"
    long_df.to_csv(out_path, index=False)
    print(
        f"[{name}] rows={len(long_df)}, "
        f"classes={sorted(long_df['flat_class'].unique().tolist())}, "
        f"range={long_df['year_month'].min()}..{long_df['year_month'].max()}, "
        f"provisional={int(long_df['is_provisional'].sum())}"
    )
    return long_df


if __name__ == "__main__":
    for table_name, config in FILES_CONFIG.items():
        clean_rvd_file(table_name, config)