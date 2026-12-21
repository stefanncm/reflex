# Reflex icon: a tap with ripples inside a replay arrow, on a blue gradient. Original artwork.
import sys, math
from PIL import Image, ImageDraw, ImageFilter
S=4; N=1024*S
grad=Image.new('RGBA',(N,N))
gd=ImageDraw.Draw(grad)
top=(64,120,255); bot=(28,40,140)
for y in range(N):
    t=y/(N-1); gd.line([(0,y),(N,y)],fill=tuple(int(top[i]*(1-t)+bot[i]*t) for i in range(3))+(255,))
img=Image.new('RGBA',(N,N),(0,0,0,0))
mask=Image.new('L',(N,N),0); ImageDraw.Draw(mask).rounded_rectangle([0,0,N-1,N-1],radius=int(N*0.225),fill=255)
img.paste(grad,(0,0),mask)
d=ImageDraw.Draw(img)
c=N/2; R=N*0.33; w=int(N*0.055)
# replay arrow: an arc of ~300 degrees with an arrow head
start,end=-60,230
d.arc([c-R,c-R,c+R,c+R],start=start,end=end,fill=(255,255,255,255),width=w)
a=math.radians(start)
px,py=c+R*math.cos(a),c+R*math.sin(a)
# head pointing along the circle (clockwise direction at start is decreasing angle)
tx,ty=math.sin(a),-math.cos(a)   # tangent for decreasing angle
nx,ny=math.cos(a),math.sin(a)
L=N*0.11
head=[(px+tx*L*0.9,py+ty*L*0.9),(px+nx*L*0.75,py+ny*L*0.75),(px-nx*L*0.75,py-ny*L*0.75)]
d.polygon(head,fill=(255,255,255,255))
# ripples + tap dot
for rr,al in [(0.20,90),(0.14,160)]:
    r=N*rr
    d.ellipse([c-r,c-r,c+r,c+r],outline=(255,255,255,al),width=int(N*0.018))
r=N*0.08
d.ellipse([c-r,c-r,c+r,c+r],fill=(255,255,255,255))
out=img.resize((1024,1024),Image.LANCZOS)
o=sys.argv[1]
out.save(o+'/icon_1024.png')
out.resize((120,120),Image.LANCZOS).save(o+'/AppIcon60x60@2x.png')
out.resize((180,180),Image.LANCZOS).save(o+'/AppIcon60x60@3x.png')
out.resize((256,256),Image.LANCZOS).save(o+'/icon.png')
out.resize((512,512),Image.LANCZOS).save(o+'/CydiaIcon.png')
