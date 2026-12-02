#!/usr/bin/env bash
# LIBRORA - one-time setup for macOS / Linux (SQL Server must be reachable,
# e.g. SQL Server for Linux or the official Docker image - see README).
set -e
cd "$(dirname "$0")"
python3 -m venv backend/.venv
backend/.venv/bin/python -m pip install --quiet --upgrade pip
backend/.venv/bin/python -m pip install --quiet -r backend/requirements.txt
cd backend
[ -f .env ] || cp .env.example .env
../backend/.venv/bin/python init_db.py --detect
../backend/.venv/bin/python init_db.py --reset
echo "Setup complete. Start with ./run.sh"
