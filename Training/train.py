"""Train a one-token browser router on the official FunctionGemma Ollama weights."""
import hashlib
import json
import random
import shutil
from pathlib import Path

import gguf
import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim
from mlx.utils import tree_flatten
from mlx_lm.models.gemma3_text import ModelArgs, Gemma3Model
from mlx_lm.tuner.lora import LoRALinear
import numpy as np
from tokenizers import Tokenizer
from data import examples, PROMPT, TOKENS

ROOT = Path(__file__).resolve().parents[1] / 'work/router-next'
SEED = 371
BATCH = 16
LENGTH = 40
SHA = 'a34dfb3d50e6bf8f2f2181863723dd638eb30e7cf9ee883a6b19fc21bff6f606'
NAMES = {
    'attn_k':'self_attn.k_proj','attn_q':'self_attn.q_proj','attn_v':'self_attn.v_proj',
    'attn_output':'self_attn.o_proj','attn_k_norm':'self_attn.k_norm','attn_q_norm':'self_attn.q_norm',
    'attn_norm':'input_layernorm','ffn_norm':'pre_feedforward_layernorm',
    'post_attention_norm':'post_attention_layernorm','post_ffw_norm':'post_feedforward_layernorm',
    'ffn_down':'mlp.down_proj','ffn_gate':'mlp.gate_proj','ffn_up':'mlp.up_proj'
}

def load():
    metadata = json.loads((ROOT/'base.json').read_text())
    src = Path(metadata['modelfile'].split('\nFROM ')[1].splitlines()[0])
    with src.open('rb') as f:
        assert hashlib.file_digest(f,'sha256').hexdigest() == SHA
    dest = ROOT/'sally.gguf'
    if dest.is_symlink() or dest.exists() and dest.samefile(src): raise ValueError('Invalid output path')
    shutil.copyfile(src, dest)
    reader = gguf.GGUFReader(dest,mode='r+')
    model = Gemma3Model(ModelArgs.from_dict(json.loads((ROOT/'config.json').read_text())))
    weights = {}
    for t in reader.tensors:
        if t.name.startswith('blk.'):
            _,i,key,_ = t.name.split('.')
            key = f'layers.{i}.{NAMES[key]}.weight'
        else: key = {'output_norm.weight':'norm.weight','token_embd.weight':'embed_tokens.weight'}[t.name]
        if t.tensor_type.name=='BF16':
            value=mx.array(t.data.view(np.uint16)).view(mx.bfloat16)
        else:
            # GGUF stores Gemma's effective normalization scale, MLX adds one.
            assert t.tensor_type.name=='F32' and 'norm' in t.name
            value=mx.array(t.data-1).astype(mx.bfloat16)
        weights[key]=value
    model.load_weights(list(weights.items()),strict=True)
    mx.eval(model.parameters())
    model.freeze()
    edits={}
    for i in range(12,18):
        attn=model.layers[i].self_attn
        for proj in ('q','v'):
            name=proj+'_proj'
            layer=LoRALinear.from_base(getattr(attn,name),r=8,scale=8,dropout=0.0)
            setattr(attn,name,layer)
            edits[f'blk.{i}.attn_{proj}.weight']=layer
    print('Trainable parameters',sum(x.size for _,x in tree_flatten(model.trainable_parameters())))
    return model,reader,edits

def encode(rows,tok):
    ids = [tok.encode(PROMPT.format(s)).ids for s,_ in rows]
    assert all(x[0]==2 and len(x)<=LENGTH for x in ids)
    labels = [tok.encode(TOKENS[y],add_special_tokens=False).ids for _,y in rows]
    assert all(len(x)==1 for x in labels)
    return (mx.array([x+[0]*(LENGTH-len(x)) for x in ids]),
            mx.array([len(x)-1 for x in ids]), mx.array([x[0] for x in labels]))

def logits(model,x,end):
    h=model(x)[mx.arange(x.shape[0]),end]
    return model.embed_tokens.as_linear(h).astype(mx.float32)

def loss(model,x,end,y):
    return nn.losses.cross_entropy(logits(model,x,end), y,reduction='mean')

def predict(model,split):
    x,end,_=split
    return mx.concatenate([mx.argmax(logits(model,x[i:i+BATCH],end[i:i+BATCH]),axis=1)
                           for i in range(0,len(x),BATCH)])

def main():
    random.seed(SEED)
    mx.random.seed(SEED)
    model,reader,edits=load()
    tok=Tokenizer.from_file(str(ROOT/'tokenizer.json'))
    train,valid,test=examples()
    x,end,y=encode(train,tok)
    validation=encode(valid,tok)
    optimizer=optim.AdamW(learning_rate=0.0002,weight_decay=0.01)
    backward=nn.value_and_grad(model,loss)
    order=list(range(len(train)))
    best=-1
    for epoch in range(5):
        random.shuffle(order)
        for i in range(0,len(order),BATCH):
            ix=mx.array(order[i:i+BATCH])
            value,grad=backward(model,x[ix],end[ix],y[ix])
            optimizer.update(model,grad)
            mx.eval(value,model.trainable_parameters(),optimizer.state)
            if i%(20*BATCH)==0: print('epoch',epoch+1,'step',i//BATCH,'loss',round(value.item(),4))
            if not np.isfinite(value.item()): raise ValueError('Non-finite loss')
        score=mx.sum(predict(model,validation)==validation[2]).item()
        print('validation',score,'/',len(valid))
        if score>best:
            best=score
            mx.save_safetensors(str(ROOT/'best.safetensors'),dict(tree_flatten(model.trainable_parameters())))
    model.load_weights(str(ROOT/'best.safetensors'),strict=False)
    split=encode(test,tok)
    guess=predict(model,split)
    print('held-out',mx.sum(guess==split[2]).item(),'/',len(test))
    for t in reader.tensors:
        if t.name in edits:
            merged=edits[t.name].fuse().weight.astype(mx.bfloat16)
            t.data.view(np.uint16)[:]=np.array(merged.view(mx.uint16))
    reader.data.flush()
    # The adapted artifact is kept local, with the original license.
    (ROOT/'Modelfile').write_text('FROM ./sally.gguf\nPARAMETER temperature 0\nPARAMETER num_predict 1\nLICENSE """'+json.loads((ROOT/'base.json').read_text())['license']+'"""\n')
    print('Saved adapter and local GGUF')
if __name__=='__main__': main()
