# Sally screen targeting benchmark

Run from the project root on macOS with Chrome, Python 3, Pillow and the listed models installed in Ollama on port 11437. All images come from synthetic fixtures. Predictions are scored offline and never sent to the desktop.

The scripts resume saved results by case ID. For fresh timings or after changing any inputs, use an empty work/webmodels directory. To re-score a complete saved run, run only the last line.

```sh
python3 Scripts/ScreenBench/web_scenes.py
python3 Scripts/ScreenBench/web_models.py muse-glimmer-1.5:latest d1:2b molmoweb2:4b mimo-v2.6:9b molmoweb2:2b molmoweb2:9b
python3 Scripts/ScreenBench/web_models.py --mode json molmoweb2:2b molmoweb2:4b molmoweb2:9b
python3 Scripts/ScreenBench/web_models.py --mode half muse-glimmer-1.5:latest mimo-v2.6:9b molmoweb2:2b molmoweb2:4b molmoweb2:9b
python3 Scripts/ScreenBench/web_models.py --mode agent640 molmoweb2:2b molmoweb2:4b molmoweb2:9b
python3 Scripts/ScreenBench/web_models.py --mode pixels mimo-v2.6:9b
python3 Scripts/ScreenBench/web_report.py --complete
```

Open outputs/Sally-WebModels.html to inspect each prediction. The CSV contains individual scores and request times. The complete run checks all 916 unique model, format and request combinations. The 20 pointing cases share seven pages and the 96 choices repeat 48 requests with reversed labels. These are paired comparisons with a small number of independent scenes.

The initial run used one unscored warm-up per configuration and a single timed attempt per case. Model downloads overlapped some earlier runs. The machine was shared and the same images recur. Treat small timing differences cautiously. The MiMo pixel test followed poor normalized coordinates and is exploratory. The native agent prompt excludes a URL after a separate pilot triggered navigation. Unsupported actions fail even when another action might achieve the goal.
