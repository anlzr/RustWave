from PIL import Image,ImageDraw,ImageFilter,ImageChops
from math import hypot
n=1024
def glow(im,x,y,r,color):
    mask=Image.radial_gradient("L").point(lambda a:max(0,255-a*1.55)).resize((2*r,2*r))
    im.paste(color,(x-r,y-r,x+r,y+r),mask)
im=Image.new("RGB",(n,n),"#4c105b")
glow(im,690,820,1100,"#641bfa")
glow(im,190,300,1080,"#ff1564")
glow(im,830,70,1000,"#ff394d")
glow(im,430,10,610,"#ff9361")
glow(im,0,940,690,"#e32cba")
mask=Image.new("L",im.size)
d=ImageDraw.Draw(mask)
# A single continuous wave with rounded tips
for x,y,end in [(196,458,574),(322,322,658),(449,201,584),(575,440,823),(702,366,702),(828,450,566)]:
    d.rounded_rectangle((x-47,y,x+47,end),47,fill=255)
shadow=Image.new("L",im.size)
shadow.paste(mask,(0,28))
im.paste("#450230",(0,0,n,n),shadow.filter(ImageFilter.GaussianBlur(34)).point(lambda a:a*0.44))
glass=Image.new("RGB",im.size,"#fffafa")
glow(glass,710,860,575,"#ffcce9")
glow(glass,180,180,490,"#ffe7c5")
im.paste(glass,(0,0),mask)
for size in [120,180,1024]:
    im.resize((size,size),Image.Resampling.LANCZOS).save(f"Resources/Icon{size}.png")
