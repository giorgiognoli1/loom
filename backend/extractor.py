import asyncio
import json
import os
import time
from pathlib import Path
from playwright.async_api import async_playwright

class LoomExtractor:
    def __init__(self, output_dir: Path):
        self.output_dir = output_dir
        self.output_dir.mkdir(exist_ok=True)

    async def extract_all(self, email, password, log_callback, progress_callback):
        async with async_playwright() as p:
            # Use a persistent user data directory to save login state
            user_data_dir = self.output_dir.parent / "user_data"
            user_data_dir.mkdir(exist_ok=True)
            
            log_callback("Starting browser in background mode...")
            # Headless = True means the browser window will NOT be visible
            context = await p.chromium.launch_persistent_context(
                user_data_dir=str(user_data_dir),
                headless=True,
                viewport={'width': 1280, 'height': 800}
            )
            page = await context.new_page()

            log_callback("Navigating to Loom login...")
            await page.goto("https://www.loom.com/login", wait_until="networkidle")

            log_callback("Attempting to log in...")
            try:
                # Add a realistic User-Agent to avoid detection
                await page.set_extra_http_headers({
                    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
                })

                email_field = page.get_by_role("textbox", name="Email")
                await email_field.wait_for(state="visible", timeout=10000)
                
                # Type email with human-like delay
                await email_field.click()
                await email_field.fill("")
                for char in email:
                    await page.keyboard.type(char, delay=100)
                    await asyncio.sleep(0.1)
                
                await asyncio.sleep(1)
                
                # Press Enter instead of clicking if button is tricky
                await page.keyboard.press("Enter")
                
                # Wait for password or next step
                await asyncio.sleep(2)
                
                # Try to find password field
                try:
                    password_field = page.get_by_role("textbox", name="Password").or_(page.locator('input[name="password"]'))
                    await password_field.wait_for(state="visible", timeout=5000)
                    await password_field.click()
                    for char in password:
                        await page.keyboard.type(char, delay=100)
                    await page.keyboard.press("Enter")
                except:
                    # Maybe it's Google login or already logged in
                    if "accounts.google.com" in page.url:
                        log_callback("⚠️ Google Login detected. Headless mode might fail here.")
                    else:
                        log_callback("Could not find password field, checking if already logged in...")
            except Exception as e:
                log_callback(f"Automated steps failed: {str(e)}")

            log_callback("Waiting for library access...")
            
            # Wait for library with high timeout
            library_detected = False
            try:
                # Wait for any video link or library indicator
                await page.wait_for_selector('a[href*="/share/"], [data-testid="library-empty-state"], h1:has-text("Personal")', timeout=60000)
                library_detected = True
            except:
                if "library" in page.url:
                    library_detected = True
                    log_callback("Library URL detected (but specific elements not found yet).")
            
            if not library_detected:
                log_callback(f"Library not detected. Current URL: {page.url}")
                log_callback("Closing in 10 seconds to allow you to see the error...")
                await asyncio.sleep(10)
                await browser.close()
                return []

            log_callback("Loom Library detected! Scanning for all videos (this may take a moment)...")
            
            # Infinite Scroll to load all videos
            log_callback(f"Current Library URL: {page.url}")
            log_callback("Starting deep scan of your library...")
            
            video_links = []
            prev_count = 0
            no_change_count = 0
            
            for attempt in range(1, 41): # 40 attempts
                # Try multiple scroll methods
                await page.keyboard.press("End")
                await page.mouse.wheel(0, 2000)
                await asyncio.sleep(2)
                
                # Get current links
                current_links = await page.eval_on_selector_all('a[href*="/share/"]', 'elements => elements.map(e => e.href)')
                current_links = list(set([l for l in current_links if "/share/" in l]))
                current_count = len(current_links)
                
                log_callback(f"Scan Attempt {attempt}/40: Found {current_count} videos...")
                
                if current_count > prev_count:
                    prev_count = current_count
                    no_change_count = 0
                else:
                    no_change_count += 1
                
                # If no new videos found for 4 attempts, we might be at the end
                if no_change_count >= 5:
                    log_callback("No new videos detected for several attempts. Finishing scan.")
                    video_links = current_links
                    break
                
                video_links = current_links

            total_videos = len(video_links)
            log_callback(f"🏁 Final Scan Result: Found {total_videos} videos in total.")

            results = []
            for i, link in enumerate(video_links):
                video_id = link.split("/")[-1]
                
                # Check if already extracted
                file_path = self.output_dir / f"{video_id}.json"
                if file_path.exists():
                    try:
                        with open(file_path, "r") as f:
                            data = json.load(f)
                            if data.get("transcript"):
                                log_callback(f"Skipping {data.get('title', video_id)}")
                                results.append(data)
                                progress_callback(i + 1, total_videos, data.get('title', ''))
                                continue
                    except: pass

                log_callback(f"Processing {i+1}/{total_videos}: {video_id}")
                
                try:
                    transcript_text = ""
                    video_title = "Untitled"

                    log_callback(f"Opening video page: {video_id}...")
                    
                    # Navigate with wait_until="load" for more stability
                    await page.goto(link, wait_until="load", timeout=60000)
                    
                    # Small wait for React to hydrate
                    await asyncio.sleep(4) 
                    
                    # Get title from multiple sources
                    video_title = await page.title()
                    if "Loom" in video_title and "|" in video_title:
                        video_title = video_title.split("|")[0].strip()
                    
                    h1 = await page.query_selector('h1')
                    if h1:
                        h1_text = await h1.inner_text()
                        if h1_text and len(h1_text) > 3:
                            video_title = h1_text

                    progress_callback(i + 1, total_videos, video_title)

                    # STRATEGY 1: Search in page content for transcript JSON
                    page_content = await page.content()
                    if '"transcript":' in page_content:
                        import re
                        match = re.search(r'"transcript":\s*(\{.*?\})', page_content)
                        if match:
                            try:
                                t_data = json.loads(match.group(1))
                                if 'text' in t_data: transcript_text = t_data['text']
                                elif 'segments' in t_data: transcript_text = "\n".join([s.get('text', '') for s in t_data['segments']])
                            except: pass

                    # STRATEGY 2: Click the Transcript tab and read DOM
                    if not transcript_text:
                        log_callback("Searching UI for transcript data...")
                        try:
                            # Try to find the transcript tab button
                            transcript_btn = await page.query_selector('button:has-text("Transcript"), [data-testid="transcript-tab"]')
                            if transcript_btn:
                                await transcript_btn.click()
                                await asyncio.sleep(3) # Wait for content to render
                        except: pass
                        
                        # Try multiple selectors for segments
                        selectors = [
                            '[data-testid="transcript-segment-text"]',
                            '[class*="transcript-segment"]',
                            '[class*="Transcript"] p',
                            'div:has(> [class*="timestamp"]) + div' # Element after timestamp
                        ]
                        
                        for sel in selectors:
                            segments = await page.query_selector_all(sel)
                            if segments:
                                log_callback(f"Found {len(segments)} segments with selector: {sel}")
                                texts = []
                                for s in segments:
                                    t = await s.inner_text()
                                    if t and len(t) > 5: texts.append(t)
                                
                                if texts:
                                    transcript_text = "\n".join(texts)
                                    break
                        
                        # Extreme fallback: Get all text from the transcript container
                        if not transcript_text:
                            container = await page.query_selector('[class*="transcript"], [id*="transcript"]')
                            if container:
                                transcript_text = await container.inner_text()
                                log_callback("Extracted via container inner_text")

                    if transcript_text:
                        result = {
                            "id": video_id,
                            "title": video_title,
                            "url": link,
                            "transcript": transcript_text,
                            "timestamp": time.strftime('%Y-%m-%d %H:%M:%S')
                        }
                        
                        with open(file_path, "w") as f:
                            json.dump(result, f, indent=2)
                        
                        results.append(result)
                        log_callback(f"✅ Saved: {video_title}")
                    else:
                        log_callback(f"❌ Could not find transcript for: {video_title}")
                        await page.screenshot(path=str(self.output_dir / f"error_{video_id}.png"))

                except Exception as e:
                    log_callback(f"⚠️ Error on {video_id}: {str(e)}")
                    # Don't let a single video error stop the whole process
                    await asyncio.sleep(2)

            log_callback("All videos processed. Task complete.")
            await context.close()
            return results
