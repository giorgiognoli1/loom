#!/bin/bash

# Kill background processes on exit
trap "kill 0" EXIT

echo "🚀 Starting Loom Transcript Extractor..."

# Start Backend
echo "Starting Backend (FastAPI)..."
cd backend
source venv/bin/activate
python3 main.py &
cd ..

# Start Frontend
echo "Starting Frontend (Vite)..."
npm run dev -- --port 3050 --host
