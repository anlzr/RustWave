"""Generate the RustWave light field once at design time. Requires NumPy."""
from pathlib import Path
import numpy as np
import struct
import zlib

n = 960
y, x = np.mgrid[-1:1:complex(n), -1:1:complex(n)]
angle = np.arctan2(y, x)
radius = np.hypot(x, y)
warp = .08*np.sin(3*angle+1.4) + .093*np.sin(5*angle+.4) + .05*np.cos(8*angle)
r = radius * (1 + warp)
def fade(value, width):
    return .5 - .5*np.tanh(value/width)
def color(rgb):
    return np.array(rgb).reshape(1,1,3)
def mix(a, b, weight):
    return a+(b-a)*weight[:,:,None]

# Soft, asymmetric outer lobes, with a warmer, brighter centre.
halo = mix(color([4,38,127]),color([1,172,154]),fade(y-.21,.18))
halo = mix(halo,color([188,37,173]),fade(x+.06,.13)*fade(y+.035,.17))
halo = mix(halo,color([192,163,0]),fade(-x-.15,.17)*fade(y+.34,.15))
halo = mix(halo,color([6,55,152]),fade(.38-y,.2))
halo *= fade(r-.745-.14*y,.135)[:,:,None]
core = mix(color([247,120,23]),color([171,184,30]),fade(-x-.15,.16))
core = mix(core,color([239,204,0]),fade(y-.06-.21*x,.23))
outer = mix(halo, core, fade(r-.515,.118))
for axis in [-2.97,-1.23,-.27]:
    beam = np.exp(-((np.sin(angle-axis)/.055)**2))
    beam *= fade(.41-radius,.12)*fade(radius-.94,.18)*fade(-np.cos(angle-axis),.1)
    outer += (beam*0.095)[:,:,None]*color([235,184,47])
outer *= (fade(abs(y)-.88,.085)*fade(abs(x)-.935,.105))[:,:,None]
noise = np.random.default_rng(42).uniform(-.65,.65,(n,n,1))
rgb = (outer+noise+.5).clip(0,255).astype('uint8')
def chunk(tag,data):
    return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
raw = b''.join(b'\0'+row.tobytes() for row in rgb)
out = b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',n,n,8,2,0,0,0))
out += chunk(b'IDAT',zlib.compress(raw,9))+chunk(b'IEND',b'')
(Path(__file__).resolve().parents[1]/'Resources'/'WaveLight.png').write_bytes(out)
