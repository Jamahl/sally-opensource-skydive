# Sally browser decisions · v2.1

Sally uses a local fine-tune of [Google FunctionGemma](https://ai.google.dev/gemma/docs/functiongemma). This model has one job. It can propose one of thirteen browser actions or defer. It receives short browser phrases and never receives screenshots, field contents, saved context or action history. The separate Glimmer planner can use those sources when appropriate. No customer conversations are used for training.

## How training is organised

- [data.py](data.py) generates 3,874 synthetic training examples and 271 validation examples using different request frames. The 1,864 defer examples in training cover questions, quotes, compound requests, negation, corrections and unrelated goals. The test phrases are excluded after normalization.
- [train.py](train.py) trains 122,880 parameters with rank-8 LoRA on the query and value projections of the last six layers. The original [Ollama model](https://ollama.com/library/functiongemma/tags) stays untouched. MLX trains on Apple silicon for five epochs. The best validation checkpoint is selected before measuring the test set. The model emits a single token. Zero means defer, then 1–8 mean new tab, new window, next tab, previous tab, reload, down, up and Find. Tokens 9, A, B, C and D propose focus address bar, back, forward, zoom in and zoom out respectively.
- [test.tsv](test.tsv) contains the 148 synthetic examples from the earlier study. [challenge.tsv](challenge.tsv) adds 64 separate phrases after training. The app rules have been revised using these checks, including a fix for “one more window”. The [navigation set](navigation.tsv) adds 80 cases. Treat these as regression suites. The [holdout](holdout.tsv) contains 52 more examples written after training, subsequently used to correct an app-launch parser conflict. Reserve fresh language for each future evaluation.
- [evaluate.py](evaluate.py) records predictions for synthetic text only. [Check.swift](Check.swift) exercises the production parser, local model client and final wording checks with no executor. A proposal that conflicts with the words is discarded. A request outside this route may still belong to a workflow, native action or Glimmer.

| Local evaluation | Simple | Native | Verified v1 | Verified v2.1 | Deferred v2.1 | Wrong | Outside requests accepted by router |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Original | 80 | 4 | 57 | 64 | 12 | 0 | 0 of 68 |
| Challenge | 32 | 3 | 24 | 29 | 0 | 0 | 0 of 32 |
| Navigation | 40 | 2 | 0 | 35 | 3 | 0 | 0 of 40 |
| Holdout | 26 | 1 | 11 | 22 | 3 | 0 | 0 of 26 |

With the same parser, the verified v2.1 pipeline handled 160/178 simple phrases including 10 direct matches. With v2.1 unavailable, the v1 fallback handled 102/178. The v1 client skips inference for navigation-only requests. Outside counts measure only proposals admitted by this router. They do not score other Sally routes.

Raw v2.1 Ollama predictions matched 126/148 original cases versus 121/148 with v1. The model alone made inappropriate proposals on 54/166 out-of-scope cases across the four sets. Keep the independent wording checks. Warm verified Swift calls took 12.9–14.8 ms at p50 and 18.9–30.5 ms at p95 across the four suites in the final run. Both versions occasionally hit the 120 ms budget under concurrent workloads. The benchmark reports those as deferrals. Timing excludes speech recognition, unrelated routing and live app response.

## Repeat the checks on this Mac

From the project root, with the local Ollama service running on port 11437, run the following commands. The trained model already exists as `sally-router:v2.1` with `sally-router:v1` fallback. The app ZIP does not contain the weights.

```sh
swift build -c release
mkdir -p work/router-next
swiftc -O -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o Training/Check.swift -o work/router-next/check
work/router-next/check Training/test.tsv Training/challenge.tsv Training/navigation.tsv Training/holdout.tsv
python3 Training/evaluate.py
```

## Train a separate candidate

The following commands use the workspace training directory and create a separate Ollama tag. Keep the existing release weights and adapter before repeating a run. The tokenizer and config are from the [matching MLX Community conversion](https://huggingface.co/mlx-community/functiongemma-270m-it-bf16). Only JSON is used from that repository.

```sh
set -e
export OLLAMA_HOST=127.0.0.1:11437
ollama pull functiongemma:270m-it-fp16
mkdir -p work/router-next
cd work/router-next
uv venv --allow-existing --python 3.12 env
uv pip install --python env/bin/python mlx==0.33.0 mlx-lm==0.32.2 gguf==0.19.0 numpy==2.5.5 tokenizers==0.23.3
curl -fsS -d '{"model":"functiongemma:270m-it-fp16"}' http://127.0.0.1:11437/api/show -o base.json
for f in config.json tokenizer.json; do
  curl -fsSL "https://huggingface.co/mlx-community/functiongemma-270m-it-bf16/resolve/bb327a9ad61044e1496a2bee2365a6b6a6684c72/$f" -o "$f"
done
env/bin/python ../../Training/train.py
ollama create sally-router:candidate -f Modelfile
env/bin/python ../../Training/evaluate.py --candidate
shasum -a 256 sally.gguf
```

The adapter, fused model and Modelfile are under `work/router-next`. New checkpoints may have different hashes. The shipping client requires an exact v2.1 or v1 weight digest, local Gemma 3 family and a successful synthetic warmup. Test a candidate separately, then update the version and digest together for a future release. Never silently replace a release tag or learn from live speech.
