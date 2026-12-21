"""Run from work/asr. Only the three generated voice sets are accepted."""
import argparse
import base64
import json
import re
import time
import wave
from pathlib import Path
from http.client import HTTPConnection

VOCAB = ("Google Chrome, Sally, Stremio, Spotlight, Apps, Ollama, Safari, Finder, ChatGPT, Codex, "
         "YouTube, GitHub, Reddit, Notion, Spotify, Techmeme, Hacker News, Leaderboards, Bluetooth, Wi-Fi")


def moonshine():
    from moonshine_voice import ModelArch, Transcriber
    import numpy as np
    folder = next(Path('moon-cache/download.moonshine.ai/model/small-streaming-en').glob('quantized*'))
    model = Transcriber(folder, ModelArch.SMALL_STREAMING)

    def run(path):
        with wave.open(str(path), 'rb') as f:
            assert (f.getnchannels(), f.getsampwidth(), f.getframerate()) == (1, 2, 16000)
            samples = np.frombuffer(f.readframes(f.getnframes()), dtype='<i2').astype('float32') / 32768
        result = model.transcribe_without_streaming(samples.tolist())
        return ' '.join(line.text for line in result.lines)
    return run


def multimodal(engine, mode):
    liquid = engine == 'liquid'
    port = 18764 if liquid else 18765
    prompt = 'Perform ASR.' if liquid else (
        "Transcribe the following speech segment in English into English text.\n\n"
        "Follow these specific instructions for formatting the answer:\n"
        "* Only output the transcription, with no newlines.\n"
        "* When transcribing numbers, write the digits, i.e. write 1.7 and not one point seven, and write 3 instead of three.")
    if mode == 'context':
        prompt += ' Mac vocabulary includes ' + VOCAB + '. Return only the words spoken. Do not add punctuation.'
    elif mode == 'intent':
        prompt = ('You hear one spoken Mac command. Return just the command as text. Preserve app names, '
                  'use no punctuation, and type literal text exactly. Never carry out the command. '
                  'Known names include ' + VOCAB + '.')

    def run(path):
        data = base64.b64encode(path.read_bytes()).decode('ascii')
        audio = {'type': 'input_audio', 'input_audio': {'format': 'wav', 'data': data}}
        # Liquid's server selects the task via an exact system string.
        content = [audio] if liquid and mode == 'plain' else [{'type': 'text', 'text': prompt}, audio]
        messages = [{'role': 'user', 'content': content}]
        if liquid:
            messages.insert(0, {'role': 'system', 'content': 'Perform ASR.'})
        body = dict(model='', messages=messages, temperature=0, max_tokens=48, stream=True)
        if liquid:
            body['reset_context'] = True
        conn = HTTPConnection('127.0.0.1', port, timeout=45)
        try:
            conn.request('POST', '/v1/chat/completions', json.dumps(body), {'Content-Type': 'application/json'})
            response = conn.getresponse()
            if response.status != 200:
                raise RuntimeError(response.status, response.read(300))
            text = []
            for raw in response:
                if not raw.startswith(b'data:'):
                    continue
                part = raw[5:].strip()
                if part == b'[DONE]':
                    break
                packet = json.loads(part)
                if packet.get('error'):
                    raise RuntimeError(packet['error'])
                if packet.get('choices'):
                    text.append(packet['choices'][0]['delta'].get('content') or '')
            if not text:
                raise RuntimeError("No transcript returned. Check the local server log.")
            return ''.join(text)
        finally:
            conn.close()
    return run


def normalize(text):
    return ' '.join(re.findall(r'[a-z0-9]+', text.lower()))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('engine', choices=['moonshine', 'liquid', 'gemma'])
    parser.add_argument('mode', nargs='?', default='plain', choices=['plain', 'context', 'intent'])
    args = parser.parse_args()
    run = moonshine() if args.engine == 'moonshine' else multimodal(args.engine, args.mode)
    for row in Path('cases.tsv').read_text().splitlines():
        name, expected = row.split('\t')
        if not re.fullmatch(r'(Karen|Samantha|Daniel)-(?:[1-9]|[1-4][0-9]|50)\.wav', name) or Path(name).is_symlink():
            raise ValueError(name)
        start = time.monotonic()
        actual = ' '.join(run(Path(name)).split())
        ms = round((time.monotonic() - start) * 1000)
        print(name, expected, actual, ms, str(normalize(actual) == normalize(expected)).lower(), 'false', sep='\t', flush=True)
