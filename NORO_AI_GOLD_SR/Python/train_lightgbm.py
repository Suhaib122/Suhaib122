"""Starter time-ordered LightGBM research pipeline for XAUUSD M5.
CSV columns: time,open,high,low,close,tick_volume; optional spread.
Labels: 0=down barrier first, 1=timeout, 2=up barrier first.
This is research scaffolding, not a production-ready trading model.
"""
import argparse, json
from pathlib import Path
import joblib
import numpy as np
import pandas as pd
from lightgbm import LGBMClassifier
from sklearn.calibration import CalibratedClassifierCV
from sklearn.metrics import classification_report, log_loss

FEATURES = ["ret1","ret3","range_atr","body_atr","upper_wick_atr",
            "lower_wick_atr","atr_pct","rsi14","ema_gap","volume_z","spread"]

def make_features(df):
    d=df.copy()
    prev=d.close.shift(1)
    tr=pd.concat([(d.high-d.low),(d.high-prev).abs(),(d.low-prev).abs()],axis=1).max(axis=1)
    atr=tr.ewm(span=14,adjust=False).mean()
    ema=d.close.ewm(span=20,adjust=False).mean()
    delta=d.close.diff()
    gain=delta.clip(lower=0).ewm(alpha=1/14,adjust=False).mean()
    loss=(-delta.clip(upper=0)).ewm(alpha=1/14,adjust=False).mean()
    rs=gain/loss.replace(0,np.nan)
    d["ret1"]=d.close.pct_change()
    d["ret3"]=d.close.pct_change(3)
    d["range_atr"]=(d.high-d.low)/atr
    d["body_atr"]=(d.close-d.open).abs()/atr
    d["upper_wick_atr"]=(d.high-d[["open","close"]].max(axis=1))/atr
    d["lower_wick_atr"]=(d[["open","close"]].min(axis=1)-d.low)/atr
    d["atr_pct"]=atr/d.close
    d["rsi14"]=100-100/(1+rs)
    d["ema_gap"]=(d.close-ema)/atr
    vol=d.tick_volume.astype(float)
    d["volume_z"]=(vol-vol.rolling(50).mean())/vol.rolling(50).std()
    if "spread" not in d: d["spread"]=0.0
    d["atr_raw"]=atr
    return d.replace([np.inf,-np.inf],np.nan)

def labels(d,horizon=12,mult=1.0):
    c=d.close.to_numpy(); h=d.high.to_numpy(); l=d.low.to_numpy(); a=d.atr_raw.to_numpy()
    y=np.full(len(d),np.nan)
    for i in range(len(d)-horizon-1):
        up=c[i]+mult*a[i]; dn=c[i]-mult*a[i]; y[i]=1
        for j in range(i+1,i+horizon+1):
            up_hit=h[j]>=up; dn_hit=l[j]<=dn
            if up_hit and dn_hit: y[i]=1; break
            if dn_hit: y[i]=0; break
            if up_hit: y[i]=2; break
    return pd.Series(y,index=d.index)

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--csv",required=True);p.add_argument("--out",default="Models")
    args=p.parse_args()
    raw=pd.read_csv(args.csv)
    required={"time","open","high","low","close","tick_volume"}
    if required-set(raw.columns): raise SystemExit(f"Missing columns: {required-set(raw.columns)}")
    raw["time"]=pd.to_datetime(raw.time,utc=True,errors="raise")
    raw=raw.sort_values("time").drop_duplicates("time").reset_index(drop=True)
    d=make_features(raw);d["target"]=labels(d)
    data=d[FEATURES+["target"]].dropna()
    if len(data)<3000: raise SystemExit("At least 3000 labelled rows recommended.")
    # Keep the final chronological segment completely untouched until evaluation.
    test_start=int(len(data)*0.8)
    train=data.iloc[:test_start];test=data.iloc[test_start:]
    cal_start=int(len(train)*0.8)
    fit=train.iloc[:cal_start];cal=train.iloc[cal_start:]
    base=LGBMClassifier(n_estimators=400,num_leaves=31,learning_rate=0.03,
        colsample_bytree=0.85,subsample=0.85,class_weight="balanced",
        random_state=17,verbosity=-1)
    base.fit(fit[FEATURES],fit.target.astype(int))
    calibrated=CalibratedClassifierCV(base,method="sigmoid",cv="prefit")
    calibrated.fit(cal[FEATURES],cal.target.astype(int))
    probs=calibrated.predict_proba(test[FEATURES]);pred=calibrated.predict(test[FEATURES])
    print(classification_report(test.target.astype(int),pred,zero_division=0))
    print("OOS log loss:",log_loss(test.target.astype(int),probs,labels=[0,1,2]))
    out=Path(args.out);out.mkdir(parents=True,exist_ok=True)
    joblib.dump(calibrated,out/"gold_sr_lightgbm.joblib")
    meta={"features":FEATURES,"class_mapping":{"0":"SELL","1":"HOLD","2":"BUY"},
          "train_rows":len(train),"test_rows":len(test),
          "test_first_time":str(raw.loc[test.index.min(),"time"]),
          "warning":"Research artifact only. ONNX export and MT5 parity test still required."}
    (out/"metadata.json").write_text(json.dumps(meta,indent=2))
if __name__=="__main__":main()
