import sys, os
from PIL import Image
import build_enhanced as B
import engine as E

which = sys.argv[1]
times = [float(x) for x in sys.argv[2].split(",")]
bg = B.bg_dark()
if which == "app":
    dur = B.mp3_dur(os.path.join(B.VO,"VO_APP.mp3"))+2.0
    pipe = B.Pipe(B.APP_VIDEO, 16.0, dur, (576,1280))
    for tt in times:
        for i in range(int(tt*B.FPS)+1): fr = pipe.frame()
        cv = E.Canvas(bg); B.scene_app(cv, tt, dur, pipe); cv.im.save(f"qa/n_app_{int(tt)}.png")
elif which == "elec":
    dur = B.mp3_dur(os.path.join(B.VO,"VO_ELEC.mp3"))+2.0
    p1=Image.open(B.PHOTO_WIDE).convert("RGB"); p2=Image.open(B.PHOTO_FRONT).convert("RGB"); p3=Image.open(B.PHOTO_SIDE).convert("RGB")
    for tt in times:
        cv = E.Canvas(bg); B.scene_electronics(cv, tt, dur, p2,p1,p3); cv.im.save(f"qa/n_elec_{int(tt)}.png")
elif which == "chair":
    dur = B.mp3_dur(os.path.join(B.VO,"VO_CHAIR.mp3"))+2.5
    c1=Image.open(B.PHOTO_CHAIR).convert("RGB"); c2=Image.open(B.PHOTO_SEAT).convert("RGB"); c3=Image.open(B.PHOTO_PANEL).convert("RGB")
    for tt in times:
        cv = E.Canvas(bg); B.scene_chair(cv, tt, dur, c1,c2,c3); cv.im.save(f"qa/n_chair_{int(tt)}.png")
elif which == "op":
    dur = B.mp3_dur(os.path.join(B.VO,"VO_OP.mp3"))+2.5
    cp = B.Pipe(B.CHAIR_VIDEO, 20.0, dur, (720,1280))
    ap = B.Pipe(B.APP_VIDEO, 16.0, dur, (576,1280))
    for tt in times:
        for i in range(int(tt*B.FPS)+1):
            cf = cp.frame(); af = ap.frame()
        cv = E.Canvas(bg); B.scene_operation(cv, tt, dur, cp, ap); cv.im.save(f"qa/n_op_{int(tt)}.png")
print("ok")
