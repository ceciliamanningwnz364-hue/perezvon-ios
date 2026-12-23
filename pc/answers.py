"""Retrieve only an approved answer index. The model never edits the answer."""
from functools import lru_cache
import numpy as np
from tone import model

@lru_cache(maxsize=1)
def tokenizer():
    from tokenizers import Tokenizer
    tok=Tokenizer.from_file("tokenizer.json")
    tok.enable_truncation(max_length=96)
    tok.enable_padding()
    return tok

vectors={}
def encode(texts):
    pending=list(dict.fromkeys(t for t in texts if t not in vectors))
    if len(vectors)+len(pending)>4096:
        vectors.clear()
        pending=list(dict.fromkeys(texts))
    for pos in range(0,len(pending),24):
        batch=pending[pos:pos+24]
        tokens=tokenizer().encode_batch(batch)
        x={"input_ids":np.array([t.ids for t in tokens],dtype=np.int64),
           "attention_mask":np.array([t.attention_mask for t in tokens],dtype=np.int64)}
        vec=model("model").run(["sentence_embedding"],x)[0]
        vec/=np.maximum(np.linalg.norm(vec,axis=1,keepdims=True),1e-8)
        vectors.update(zip(batch,vec))
    return np.array([vectors[t] for t in texts])

def match(text,groups):
    questions=[q for group in groups for q in group]
    values=encode([text]+questions)
    scores=values[1:] @ values[0]
    offset=0
    best=[]
    for i,group in enumerate(groups,1):
        best.append((max(scores[offset:offset+len(group)]),i))
        offset+=len(group)
    best.sort(reverse=True)
    score,idx=best[0]
    if score<.885 or len(best)>1 and score-best[1][0]<.055:
        return 0
    return idx
