import os
import json
import asyncio
from fastapi import FastAPI, HTTPException, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List, Optional
from extractor import LoomExtractor
from pathlib import Path

app = FastAPI()

# Enable CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Storage for results (Absolute path to be safe)
BASE_DIR = Path(__file__).parent.parent.absolute()
OUTPUT_DIR = BASE_DIR / "transcripts"
OUTPUT_DIR.mkdir(exist_ok=True)

class LoginRequest(BaseModel):
    email: str
    password: str

class ExtractionStatus:
    def __init__(self):
        self.is_running = False
        self.progress = 0
        self.total = 0
        self.current_video = ""
        self.logs = []
        self.results = []

status = ExtractionStatus()

@app.post("/api/start-extraction")
async def start_extraction(request: LoginRequest, background_tasks: BackgroundTasks):
    if status.is_running:
        raise HTTPException(status_code=400, detail="Extraction already in progress")
    
    status.is_running = True
    status.progress = 0
    status.logs = ["Starting extraction..."]
    status.results = []
    
    background_tasks.add_task(run_extraction_task, request.email, request.password)
    return {"message": "Extraction started"}

@app.get("/api/status")
async def get_status():
    return {
        "is_running": status.is_running,
        "progress": status.progress,
        "total": status.total,
        "current_video": status.current_video,
        "logs": status.logs[-10:], # Return last 10 logs
        "results": status.results
    }

@app.get("/api/transcripts")
async def list_transcripts():
    files = []
    for f in OUTPUT_DIR.glob("*.json"):
        with open(f, "r") as j:
            data = json.load(j)
            files.append(data)
    return files

@app.get("/api/export")
async def export_transcripts():
    files = []
    for f in OUTPUT_DIR.glob("*.json"):
        with open(f, "r") as j:
            data = json.load(j)
            files.append(data)
    
    return {"count": len(files), "data": files}

async def run_extraction_task(email, password):
    extractor = LoomExtractor(OUTPUT_DIR)
    try:
        def log_callback(msg):
            status.logs.append(msg)
            print(msg)

        def progress_callback(current, total, video_title):
            status.progress = current
            status.total = total
            status.current_video = video_title

        results = await extractor.extract_all(email, password, log_callback, progress_callback)
        status.results = results
        status.logs.append("Extraction completed successfully!")
    except Exception as e:
        status.logs.append(f"Error: {str(e)}")
    finally:
        status.is_running = False

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8050)
