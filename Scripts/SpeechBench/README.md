# Sally speech comparison

Run from the repository root on an Apple silicon Mac with macOS 26, English dictation assets, Karen, Daniel and Samantha voices, ffmpeg, Homebrew whisper-cpp and ggml. Pass the absolute path of the model, for example

    zsh Scripts/SpeechBench/run.sh "$PWD/work/asr/small.en-q5.bin"

The local trial used whisper.cpp 1.9.2 and [small.en Q5_1](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-small.en-q5_1.bin) with SHA-256 bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30. The script only uses local assets. Generated audio and transcripts stay under work/asr. It never activates the microphone or executes commands.

## Local results

12 English phrases across 3 synthetic voices, 36 identical clips per configuration. A single pass per configuration. Base hints are Sally's static vocabulary without user workflows or runtime app names. Extra hints include Open Apps and common command verbs. Those hints were selected after inspecting baseline errors. Treat this as an exploratory comparison.

| Engine and hints | Normalized transcripts | Direct actions | Median ms |
|---|---:|---:|---:|
| Apple Dictation, base | 32 | 33 | 356 |
| Apple Dictation, extra | 33 | 34 | 361 |
| Whisper, none | 18 | 18 | 57 |
| Whisper, base | 30 | 30 | 63 |
| Whisper, extra comma-separated | 33 | 23 | 67 |
| Whisper, extra space-separated | 32 | 29 | 63 |

Apple time runs from the last audible block to a final callback during real-time replay. Whisper time covers greedy inference with the full clip already available. It excludes speech endpoint detection and model loading. These timings cannot establish a real-time speed advantage.

Text scoring ignores punctuation and case. Direct action scoring compares SallyCore's parsed result against the reference phrase's parse, ignoring capitalization only for app names and click targets. Typed text must match exactly. A correct route does not test UI execution. Inspect each TSV for the expected and actual phrase, timing, normalized match, correct partial observed, parsed action and partial history.

The Australian voice produced “Open abs and type in Stremio” despite a late partial containing “Open apps”. Adding command hints fixed that clip. No full correct provisional phrase regressed to an incorrect final in the baseline. The corpus does not establish the cause of any individual user's failure. Whisper sometimes copied prompt punctuation and often spelled the app “Streamio”. Test human recordings and held-out names before choosing a new default.

## Apple and NVIDIA follow-up

Place [Parakeet TDT 0.6B v3 Q8_0](https://huggingface.co/ggml-org/parakeet-GGUF) in work/asr/parakeet-q8.bin. Run zsh Scripts/SpeechBench/alternatives.sh after the original run. Sally already uses SpeechAnalyzer. The alternative switches from DictationTranscriber to SpeechTranscriber with fast results. Its explicit cutoff produced punctuation fragments, so the second pass lets it finalize naturally with extra silence. Each engine uses the same 36 utterances.

| Configuration | Direct routes | Median ms |
|---|---:|---:|
| Current Apple Dictation | 33 | 356 |
| Apple SpeechTranscriber with forced cutoff | 0 | 383 |
| Apple SpeechTranscriber with natural finalization | 18 | 943 |
| Parakeet full audio, inference only | 18 | 35 |
| Parakeet simulated cutoff plus inference | 19 | 334 |

The simulated cutoff feeds 20 ms blocks to Sally’s silence detector without partials. It adds the resulting silence interval to measured inference time. This is an estimate, not a live microphone measurement. The raw output is scored without repairing punctuation or names. These results apply to these configurations, synthetic speakers and direct parser only.

## Personal comparison

Sally Voice Lab 2 compares Apple, NVIDIA, Liquid and Google Gemma on one utterance. Pause Sally and Copy My Workflow first. Choose a phrase set, press Record phrase, wait for Speak now, then press Stop and compare. The lab waits for 100 ms of input before prompting. The editable reference is never passed to the recognizers. Copy results retains repeated takes in order. Copy before closing the window.

Each of five sets includes ten prompts. Words match compares words ignoring punctuation and case. It distinguishes numbers written as digits from words. The direct command preview is separate. A vertical bar in Apple’s text separates final segments. Correct text can still have no direct command.

To replay all 50 with Karen, run `zsh Scripts/SpeechBench/phrases.sh` after the original and alternative benchmarks. Then run `zsh Scripts/SpeechBench/local.sh liquid phrases` and `zsh Scripts/SpeechBench/local.sh gemma phrases`. Compare normalized words in work/asr/phrases. The scripts compare transcription only because some requests have no direct route. The Apple CLI additionally requires one final segment.

Build with `zsh Scripts/SpeechBench/build-voice.sh` after building Sally. Keep the Parakeet file above. Put the four Q4_0 GGUF files from [Liquid LFM2.5 Audio](https://huggingface.co/LiquidAI/LFM2.5-Audio-1.5B-GGUF) in work/asr/liquid and extract the repository’s macOS arm64 runner archive into work/asr/liquid/runner. Include the [Google Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) assets described below. This Mac uses Homebrew libraries for Parakeet. Liquid and Gemma each run in a temporary process listening only on loopback during each comparison. The first comparison includes startup. Processes close on quit or after 60 idle seconds. Gemma uses a fixed Mac vocabulary. Liquid uses plain ASR. The UI is for accuracy testing. No audio is saved. The test uses the static Sally vocabulary without workflow or running app hints. It displays the raw text and direct interpretation. Copy results places transcripts on the system clipboard only when requested.

## Additional local engines

Run the existing corpus generation and action scorer first. Run `zsh Scripts/SpeechBench/controls.sh` to make eight extra commands and four non-command phrases in the Australian voice. These evaluate unwanted corrections and false direct triggers. They do not evaluate Sally's model fallback. The scripts never execute the recognized text.

* Run `zsh Scripts/SpeechBench/local.sh liquid` with the same Liquid files as Voice Lab. The required system task is “Perform ASR.” Context and intent variants add text in the user message. The runner rejects custom system tasks, so those attempts were excluded.
* Run `zsh Scripts/SpeechBench/local.sh gemma` with Google's Gemma 4 E2B IT QAT q4_0 weights and multimodal projector in `~/Library/Application Support/Sally/Models/Gemma/`. Extract llama.cpp release llama-b13563 for macOS arm64 into its `runner/` subfolder. Gemma builds verify the two local GGUF files and package only the runner. Each Mac needs the weights installed locally. Both servers are temporary and listen only on loopback.
* For Moonshine use moonshine-voice 0.1.6 in an isolated Python environment. From work/asr call get_model_for_language('en', ModelArch.SMALL_STREAMING, cache_root=Path('moon-cache')), then run `python ../../Scripts/SpeechBench/local.py moonshine >moon.tsv` and `./actions moon.tsv`. The streaming model was tested on complete clips.

Full clip timings start with the audio available, exclude model load and endpoint detection, and include local request handling. The original Apple timing starts at the last audible block. Do not treat them as equivalent latency measurements.

| Engine | Direct actions / 36 | Median full clip ms | Additional commands / 8 | Unwanted actions / 4 |
|---|---:|---:|---:|---:|
| Apple Dictation baseline | 33 | — | 7 | 0 |
| Moonshine Small Streaming | 17 | 59 | — | — |
| Liquid ASR | 18 | 76 | 4 | 0 |
| Liquid with vocabulary | 18 | 103 | 4 | 0 |
| Liquid with command instructions | 12 | 105 | 4 | 0 |
| Gemma plain | 19 | 158 | 6 | 0 |
| Gemma with vocabulary | 29 | 188 | 6 | 0 |
| Gemma with command instructions | 27 | 161 | 3 | 2 |

### Expanded phrase replay

One pass of 50 synthetic Karen clips. The last column additionally accepts numeric formatting for fifteen minutes, thirty percent and fifty dollars when the units survive. Gemma with vocabulary omitted dollars on the price example, which remains a miss. These are transcript scores, independent of the direct action scores above.

| Recognizer | Words match / 50 | Allow numeric formatting / 50 |
|---|---:|---:|
| Apple | 33 | 36 |
| NVIDIA Parakeet | 38 | 41 |
| Liquid ASR | 38 | 38 |
| Gemma plain | 31 | 34 |
| Gemma with vocabulary | 35 | 37 |

Liquid turned “Type the words click the second link” into “Click the second link.” A transcript score alone cannot establish that a recognizer is suitable for executing commands.
