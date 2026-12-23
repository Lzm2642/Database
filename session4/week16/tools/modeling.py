"""Week16 简单线性回归建模模块（黎子木 A1—A4）。

输入：Week15 的 feature_dataset.csv（一商品一天一行）。
输出：model_metrics.md、prediction_sample.csv、model_coefficients.csv、modeling_summary.json。

特征只使用预测日之前的信息：
- lag_1：前 1 天销量
- lag_7：前 7 天销量
- rolling_mean_7：前 7 天平均销量（不包含当天）
- day_of_week：星期（0=周一，6=周日）
- is_weekend：是否周末
- is_holiday：是否节假日

每个在售商品单独训练一个 LinearRegression；训练集和测试集按日期先后划分。
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score

TRAIN_END = pd.Timestamp("2026-11-27")
TEST_START = pd.Timestamp("2026-11-28")
FEATURES = [
    "lag_1",
    "lag_7",
    "rolling_mean_7",
    "day_of_week",
    "is_weekend",
    "is_holiday",
]
TARGET = "sales_qty"


def build_features(df: pd.DataFrame) -> pd.DataFrame:
    """按商品构造历史特征；滞后/滚动窗口只看当前日期之前。"""
    data = df.copy()
    data["sale_date"] = pd.to_datetime(data["sale_date"])
    data = data.sort_values(["product_code", "sale_date"]).reset_index(drop=True)
    grouped = data.groupby("product_code", sort=False)[TARGET]
    data["lag_1"] = grouped.shift(1)
    data["lag_7"] = grouped.shift(7)
    data["rolling_mean_7"] = data.groupby("product_code", group_keys=False)[TARGET].transform(
        lambda s: s.shift(1).rolling(7, min_periods=7).mean()
    )
    data["day_of_week"] = data["sale_date"].dt.dayofweek.astype(int)
    data["is_weekend"] = data["is_weekend"].astype(int)
    data["is_holiday"] = data["is_holiday"].astype(int)
    return data


def valid_model_rows(data: pd.DataFrame) -> pd.DataFrame:
    """特征构造完成、可用于训练/测试的行（前 7 天因窗口不足剔除）。"""
    return data.dropna(subset=FEATURES + [TARGET]).copy()


def train_and_evaluate(data: pd.DataFrame):
    """按商品训练模型并在时间测试集上评估。"""
    rows = valid_model_rows(data)
    train = rows[rows["sale_date"] <= TRAIN_END].copy()
    test = rows[rows["sale_date"] >= TEST_START].copy()

    if train.empty or test.empty:
        raise ValueError("训练集或测试集为空，请检查日期范围和特征窗口")
    if train["sale_date"].max() >= test["sale_date"].min():
        raise ValueError("时间泄漏：训练集最大日期必须早于测试集最小日期")

    predictions: list[pd.DataFrame] = []
    metrics_rows: list[dict] = []
    coefficient_rows: list[dict] = []
    models: dict = {}

    for code, train_group in train.groupby("product_code", sort=True):
        test_group = test[test["product_code"] == code].copy()
        if test_group.empty:
            continue
        model = LinearRegression()
        model.fit(train_group[FEATURES], train_group[TARGET])
        raw = model.predict(test_group[FEATURES])
        nonneg = np.maximum(raw, 0)
        test_group["predicted_qty_raw"] = raw
        test_group["predicted_qty_nonneg"] = nonneg
        test_group["abs_error"] = np.abs(test_group[TARGET].to_numpy() - nonneg)
        predictions.append(test_group)
        models[code] = model

        metrics_rows.append(
            {
                "product_code": code,
                "product_name": train_group["product_name"].iloc[0],
                "n_train": int(len(train_group)),
                "n_test": int(len(test_group)),
                "mae": float(mean_absolute_error(test_group[TARGET], nonneg)),
                "rmse": float(math.sqrt(mean_squared_error(test_group[TARGET], nonneg))),
                "r2": float(r2_score(test_group[TARGET], nonneg)),
                "mean_actual": float(test_group[TARGET].mean()),
                "mean_pred": float(np.mean(nonneg)),
                "naive_lag1_mae": float(
                    np.mean(np.abs(test_group[TARGET].to_numpy() - test_group["lag_1"].to_numpy()))
                ),
            }
        )
        coefficient_rows.append(
            {
                "product_code": code,
                "intercept": float(model.intercept_),
                **{name: float(coef) for name, coef in zip(FEATURES, model.coef_)},
            }
        )

    if not predictions:
        raise ValueError("没有任何商品完成预测")
    prediction_df = pd.concat(predictions, ignore_index=True).sort_values(
        ["product_code", "sale_date"]
    )
    overall = {
        "rows_train": int(len(train)),
        "rows_test": int(len(test)),
        "products": int(len(metrics_rows)),
        "train_min": str(train["sale_date"].min().date()),
        "train_max": str(train["sale_date"].max().date()),
        "test_min": str(test["sale_date"].min().date()),
        "test_max": str(test["sale_date"].max().date()),
        "features": FEATURES,
        "overall_mae": float(mean_absolute_error(prediction_df[TARGET], prediction_df["predicted_qty_nonneg"])),
        "overall_rmse": float(math.sqrt(mean_squared_error(prediction_df[TARGET], prediction_df["predicted_qty_nonneg"]))),
        "overall_r2": float(r2_score(prediction_df[TARGET], prediction_df["predicted_qty_nonneg"])),
        "naive_lag1_mae": float(
            np.mean(np.abs(prediction_df[TARGET].to_numpy() - prediction_df["lag_1"].to_numpy()))
        ),
    }
    return overall, prediction_df, pd.DataFrame(metrics_rows), coefficient_rows, models


def write_metrics_markdown(path: Path, overall: dict, metrics: pd.DataFrame) -> None:
    lines = [
        "# Week16 线性回归模型评估",
        "",
        f"- 训练集：{overall['train_min']} 至 {overall['train_max']}，{overall['rows_train']} 行",
        f"- 测试集：{overall['test_min']} 至 {overall['test_max']}，{overall['rows_test']} 行",
        f"- 商品数：{overall['products']}",
        f"- 特征：`{', '.join(overall['features'])}`",
        f"- 总体 MAE：{overall['overall_mae']:.4f}",
        f"- 总体 RMSE：{overall['overall_rmse']:.4f}",
        f"- 总体 R²：{overall['overall_r2']:.4f}",
        f"- 最近一天滞后基线 MAE：{overall['naive_lag1_mae']:.4f}",
        "",
        "## 按商品结果",
        "",
        "| 商品 | 名称 | 训练行 | 测试行 | MAE | RMSE | R² | 实际均值 | 预测均值 | lag1基线MAE |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for _, row in metrics.iterrows():
        lines.append(
            f"| {row['product_code']} | {row['product_name']} | {int(row['n_train'])} | {int(row['n_test'])} | "
            f"{row['mae']:.4f} | {row['rmse']:.4f} | {row['r2']:.4f} | "
            f"{row['mean_actual']:.2f} | {row['mean_pred']:.2f} | {row['naive_lag1_mae']:.4f} |"
        )
    lines += [
        "",
        "## 口径说明",
        "",
        "- 每个在售商品单独拟合 `LinearRegression`；",
        "- 测试集为时间上最后的 15 天，绝不参与训练；",
        "- 特征仅使用预测日之前的销量（lag/rolling），不使用预测日销量；",
        "- 预测值写回时区分原始值 `predicted_qty_raw` 和非负值 `predicted_qty_nonneg`；",
        "- 补货建议的整数化由后续主流程按 `ceil` 处理，本周评估使用非负预测值。",
    ]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description="Week16 线性回归建模与评估")
    parser.add_argument(
        "--input",
        default=str(Path(__file__).resolve().parents[2] / "week15" / "data" / "feature_dataset.csv"),
        help="Week15 feature_dataset.csv 路径",
    )
    parser.add_argument(
        "--output-dir",
        default=str(Path(__file__).resolve().parents[1] / "result"),
        help="输出目录",
    )
    args = parser.parse_args()
    out = Path(args.output_dir)
    out.mkdir(parents=True, exist_ok=True)

    df = pd.read_csv(args.input)
    data = build_features(df)
    overall, prediction, metrics, coefficients, models = train_and_evaluate(data)
    write_metrics_markdown(out / "model_metrics.md", overall, metrics)
    prediction.to_csv(out / "prediction_sample.csv", index=False, encoding="utf-8-sig")
    pd.DataFrame(coefficients).to_csv(out / "model_coefficients.csv", index=False, encoding="utf-8-sig")
    (out / "modeling_summary.json").write_text(
        json.dumps(
            {
                "overall": overall,
                "metrics": metrics.to_dict(orient="records"),
                "artifacts": {
                    "model_metrics": "model_metrics.md",
                    "prediction_sample": "prediction_sample.csv",
                    "model_coefficients": "model_coefficients.csv",
                },
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"rows_train={overall['rows_train']} rows_test={overall['rows_test']} products={overall['products']}")
    print(f"overall_mae={overall['overall_mae']:.4f} overall_rmse={overall['overall_rmse']:.4f}")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
