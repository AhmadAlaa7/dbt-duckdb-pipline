# dbt + DuckDB Job Postings Pipeline

[![dbt build & publish](https://github.com/AhmadAlaa7/dbt-duckdb-pipline/actions/workflows/dbt-build.yml/badge.svg)](https://github.com/AhmadAlaa7/dbt-duckdb-pipline/actions)
![Python](https://img.shields.io/badge/python-3.14%2B-blue)
![dbt](https://img.shields.io/badge/dbt-core-orange)
![DuckDB](https://img.shields.io/badge/DuckDB-warehouse-yellow)

An end-to-end analytics engineering pipeline that turns raw job-posting Parquet files into a clean, tested and documented analytical warehouse using **dbt** and **DuckDB**. The whole pipeline is automated with **GitHub Actions**: it rebuilds the warehouse on every push and every week, then publishes the resulting `prod.duckdb` file as a GitHub Release.

![dbt pipeline](img/dbt_pipeline.png)

---

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Data Source](#data-source)
- [Data Models](#data-models)
- [Getting Started](#getting-started)
- [Running the Pipeline](#running-the-pipeline)
- [Data Tests & Documentation](#data-tests--documentation)
- [CI/CD](#cicd)
- [Using the Published Warehouse](#using-the-published-warehouse)
- [Future Improvements](#future-improvements)
- [Acknowledgments](#acknowledgments)

---

## Overview

The project covers the full flow from raw files to analysis-ready tables:

1. **Extract**: download 12 months of raw job postings (Parquet) into `data/raw/`.
2. **Transform**: dbt reads the Parquet files directly through DuckDB's external-file support and builds cleaned and aggregated tables.
3. **Test & Document**: dbt data tests and `persist_docs` keep the schema validated and the descriptions stored inside the database.
4. **Publish**: CI uploads the built `prod.duckdb` as a release asset, so anyone can download and query the warehouse without running anything.

## Architecture

```mermaid
flowchart LR
    A[GitHub Release<br/>dataset-v1] -->|scripts/download_data.py| B[(data/raw<br/>Parquet files)]
    B -->|dbt source: raw.job_postings| C[job_postings]
    C --> D[job_per_month]
    C --> E[top_locations]
    D --> F[month_summary]
    C & D & E & F --> G[(prod.duckdb)]
    G -->|GitHub Actions| H[GitHub Release<br/>warehouse]
```

## Tech Stack

| Component | Tool |
|-----------|------|
| Transformation | [dbt](https://www.getdbt.com/) |
| Warehouse / Query engine | [DuckDB](https://duckdb.org/) |
| Raw storage format | Parquet |
| Package & environment manager | [uv](https://docs.astral.sh/uv/) |
| Orchestration / CI | GitHub Actions |
| Language | Python 3.14+ |

## Project Structure

```
.
├── .github/workflows/     # CI pipeline (build + publish)
├── CI/
│   └── profiles.yml       # dbt profile used by CI (DuckDB, prod target)
├── analytics/             # dbt project
│   ├── dbt_project.yml
│   ├── models/
│   │   ├── sources.yml        # raw Parquet source definition
│   │   ├── schema.yml         # model docs + data tests
│   │   ├── job_postings.sql
│   │   ├── job_per_month.sql
│   │   ├── top_locations.sql
│   │   └── month_summary.sql
│   ├── macros/ seeds/ snapshots/ analyses/ tests/
│   └── prod.duckdb        # generated warehouse
├── data/
│   └── raw/               # downloaded Parquet files (git-ignored)
├── img/                   # diagrams and screenshots
├── scripts/
│   └── download_data.py   # downloads the raw dataset
├── main.py
├── pyproject.toml
└── uv.lock
```

## Data Source

The raw data comes from the public dataset of the [dbt Analytics Engineering Course](https://github.com/lukebarousse/dbt_Analytics_Engineering_Course) by Luke Barousse (release tag `dataset-v1`):

- `raw_job_postings_YYYY-MM.parquet`: one file per month, from **2025-07** to **2026-06** (12 files)
- `raw_job_skills.parquet`: job skills data

Total size is roughly **85 MB**. dbt reads the monthly postings files directly with a glob pattern, so no loading step is needed:

```yaml
# analytics/models/sources.yml
sources:
  - name: raw
    tables:
      - name: job_postings
        config:
          external_location: "../data/raw/raw_job_postings_*.parquet"
```

## Data Models

All models are materialized as **tables** (set in `dbt_project.yml`).

### Model DAG

`job_postings` is the base model. `top_locations` and `job_per_month` are built from it, and `month_summary` depends on both `job_postings` and `job_per_month`.

![dbt model DAG](img/DAG-Pipeline.jpeg)

### Models

| Model | Description |
|-------|-------------|
| `job_postings` | Cleaned and transformed job postings (job id, title, company, location, source platform, schedule type, work-from-home flag, search date and search term). |
| `job_per_month` | Job postings aggregated by month and role (`month`, `role`, `job_count`). |
| `top_locations` | Job postings aggregated by location (`job_location`, `job_count`). |
| `month_summary` | One row per month with `total_postings`, `remote_postings` and `pct_remote` (share of remote postings, in percent). |

## Getting Started

### Prerequisites

- Python **3.14+** (pinned in `.python-version`)
- [uv](https://docs.astral.sh/uv/getting-started/installation/)

### Installation

```bash
git clone https://github.com/AhmadAlaa7/dbt-duckdb-pipline.git
cd dbt-duckdb-pipline

# Install dependencies from pyproject.toml / uv.lock
uv sync
```

## Running the Pipeline

**1. Download the raw data** (run from the repo root; files that already exist are skipped):

```bash
uv run python scripts/download_data.py
```

**2. Build the warehouse** (from inside the dbt project folder):

```bash
cd analytics
uv run dbt build --profiles-dir ../CI
```

`dbt build` runs the models and their tests in dependency order. The result is written to `analytics/prod.duckdb`.

**3. (Optional) Query the results** with the DuckDB CLI:

```bash
duckdb analytics/prod.duckdb "SELECT * FROM month_summary ORDER BY month;"
```

## Data Tests & Documentation

- Tests are declared in `analytics/models/schema.yml` (currently a `not_null` test on `job_postings.job_title`).
- Every model and column is documented in `schema.yml`, and `persist_docs` writes those descriptions into the DuckDB database itself.
- To generate and browse the dbt documentation site and lineage graph:

```bash
cd analytics
uv run dbt docs generate --profiles-dir ../CI
uv run dbt docs serve --profiles-dir ../CI
```

## CI/CD

The workflow `dbt build & publish` (`.github/workflows`) runs:

| Trigger | When |
|---------|------|
| `push` | On every push to `master` |
| `schedule` | Every Thursday at 00:00 UTC |
| `workflow_dispatch` | Manually from the Actions tab |

Steps:

1. Check out the repo and set up `uv`
2. `uv sync` to install dependencies
3. `python scripts/download_data.py` to fetch the raw data
4. `dbt build --profiles-dir ../CI` inside `analytics/`
5. Create (if needed) a GitHub Release named **`warehouse`** and upload `analytics/prod.duckdb` to it, overwriting the previous file

## Using the Published Warehouse

You don't need to run the pipeline to explore the results. Download the latest built database from the [`warehouse` release](https://github.com/AhmadAlaa7/dbt-duckdb-pipline/releases/tag/warehouse) and open it with DuckDB:

```bash
duckdb prod.duckdb
```

```sql
SELECT * FROM top_locations ORDER BY job_count DESC LIMIT 10;
```

## Future Improvements

- Add more data tests (`unique` on `job_id`, `accepted_values`, relationships between models)
- Introduce a staging layer between the raw source and the final models
- Use the `raw_job_skills` file to build a skills analysis model
- Add a `dev` target for local development alongside `prod`
- Add dbt source freshness checks and a BI dashboard on top of the warehouse

## Acknowledgments

Dataset and course material by [Luke Barousse](https://github.com/lukebarousse/dbt_Analytics_Engineering_Course).