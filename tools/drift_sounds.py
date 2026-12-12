"""Generate short, original synthesized cues. No audio files required."""
from pathlib import Path
from math import sin, tau, exp
import wave
from array import array
import sys

ROOT = Path(__file__).resolve().parents[1] / "assets" / "sounds"
RATE = 24000

def save(name, seconds, make):
    # A short raised onset and tail keep loops of rapid pulse cues click-free.
    data = array("h")
    for idx in range(int(seconds * RATE)):
        t = idx / RATE
        fade = max(0, min(1, t / .002, (seconds-t) / .018))
        data.append(round(max(-1,min(1,make(t) * fade)) * 29400))
    if sys.byteorder == "big":
        data.byteswap()
    with wave.open(str(ROOT / (name + ".wav")), "wb") as stream:
        stream.setparams((1,2,RATE,len(data),"NONE","not compressed"))
        stream.writeframes(data.tobytes())

def ping(t, start, end, fall):
    return sin(tau * (end*t+(start-end)*fall*(1-exp(-t/fall))))

for name, start, end, duration in [("helix",900,145,.23),("wisp",1580,265,.32)]:
    def main(t):
        return (.58*ping(t,start,end,.037)*exp(-t*14) +
                .32*ping(t,241,59,.023)*exp(-t*21) +
                .082*ping(t,start*1.72,end*1.5,.064)*exp(-t*11))
    save(name,duration,main)
    save(name+"_far",duration+.09,lambda t: .41*main(t*.8) + .18*main(max(0,t-.042)))
save("pulse_ready",.21,lambda t: .32*ping(t,440,1080,.032)*exp(-t*14) +
     .17*sin(1510*t*tau)*exp(-t*24))
