# Gera o mestre e todos os icones do logotipo "bolacha" a partir de original.png
import numpy as np, base64, io, os, json, sys
from PIL import Image
D=os.path.dirname(os.path.abspath(__file__)); Z=os.path.dirname(D)
A=Z+'/wt-logo-app/'; S=Z+'/wt-logo-site/'
o=Image.open(D+'/original.png').convert('RGB'); a=np.asarray(o).astype(float); h,w=a.shape[:2]
g=(a[...,1]-np.maximum(a[...,0],a[...,2]))>70
pts=[];c=np.array([w/2,h/2])
for t in np.linspace(0,2*np.pi,1440,endpoint=False):
    for r in np.arange(640,560,-.5):
        x,y=c+r*np.array([np.cos(t),np.sin(t)])
        if 1<=x<w-2 and 1<=y<h-2 and g[int(round(y)),int(round(x))]:
            if r<639: pts.append((x,y))
            break
p=np.array(pts)
for _ in range(4):
    M=np.c_[2*p,np.ones(len(p))]; s=np.linalg.lstsq(M,(p**2).sum(1),rcond=None)[0]
    cx,cy=s[:2]; R=np.sqrt(s[2]+cx*cx+cy*cy); e=np.hypot(p[:,0]-cx,p[:,1]-cy)-R
    p=p[abs(e)<3*max(e.std(),3)]
print('circulo',cx,cy,R,'desvio',e.std(),e.min(),e.max(),len(p))
# o contorno desenhado nao e um circulo exato: raio por angulo (Fourier de ordem 6)
T=lambda t:np.stack([np.ones_like(t)]+[fn(k*t) for k in range(1,7) for fn in (np.cos,np.sin)],-1)
th=np.arctan2(p[:,1]-cy,p[:,0]-cx); rr=np.hypot(p[:,0]-cx,p[:,1]-cy); ok=np.ones(len(p),bool)
for _ in range(4):
    cf=np.linalg.lstsq(T(th[ok]),rr[ok],rcond=None)[0]; e=rr-T(th)@cf; ok=abs(e)<max(3*e[ok].std(),.5)
print('contorno desvio',e[ok].std(),ok.sum(),len(p),'raio',(T(th)@cf).min(),(T(th)@cf).max())
N=int(np.ceil(2*(T(th)@cf).max()))+4
yy,xx=np.mgrid[0:N,0:N]; X=xx-(N-1)/2; Y=yy-(N-1)/2; d=np.hypot(X,Y)
R=T(np.arctan2(Y,X))@cf-1.5
R=np.minimum(R,np.minimum(np.where(X>0,w-1-cx,cx)/np.maximum(abs(X),1e-6),np.where(Y>0,h-1-cy,cy)/np.maximum(abs(Y),1e-6))*d+.0)
f=np.minimum(1,(R-3)/np.maximum(d,1))            # so os 3 px da borda: cor puxada de dentro (sem halo)
sx=np.clip(np.where(f<1,X*f,X)+cx,0,w-1); sy=np.clip(np.where(f<1,Y*f,Y)+cy,0,h-1)
x0=sx.astype(int).clip(0,w-2);y0=sy.astype(int).clip(0,h-2);u=(sx-x0)[...,None];v=(sy-y0)[...,None]
rgb=(a[y0,x0]*(1-u)+a[y0,x0+1]*u)*(1-v)+(a[y0+1,x0]*(1-u)+a[y0+1,x0+1]*u)*v
al=np.clip(R-d+.5,0,1)*255
m=Image.fromarray(np.dstack([rgb,al]).round().astype('uint8'),'RGBA'); m.save(D+'/mestre.png',optimize=True); print('mestre',m.size)
def disco(n): # reducao com alfa premultiplicado
    q=np.asarray(m).astype(float); k=q[...,3:]/255
    ch=[np.asarray(Image.fromarray(x.astype('float32'),'F').resize((n,n),Image.LANCZOS)) for x in (q[...,0]*k[...,0],q[...,1]*k[...,0],q[...,2]*k[...,0],k[...,0])]
    k2=np.clip(ch[3],0,1); r=[np.clip(x/np.maximum(k2,1e-3),0,255) for x in ch[:3]]
    return Image.fromarray(np.dstack(r+[k2*255]).round().astype('uint8'),'RGBA')
def arte(n,frac,fundo=None):
    k=round(n*frac); k-=(n-k)%2; im=Image.new('RGBA',(n,n),(255,255,255,255 if fundo else 0)); b=disco(k); im.alpha_composite(b,((n-k)//2,)*2)
    return im.convert('RGB') if fundo else im
def sv(im,f):
    os.makedirs(os.path.dirname(f),exist_ok=True); im.save(f,**({'quality':92,'method':6} if f.endswith('webp') else {'optimize':True}))
# lojas
sv(arte(1024,.94,1),D+'/appstore-1024.png'); sv(arte(512,.94,1),D+'/googleplay-512.png')
# app
import re
ic=A+'ios/Runner/Assets.xcassets/AppIcon.appiconset/'
for n in os.listdir(ic):
    z=re.match(r'Icon-App-([\d.]+)x[\d.]+@(\d)x',n)
    if z: sv(arte(round(float(z[1])*int(z[2])),.94,1),ic+n)
li=A+'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage'
for k,sfx in ((1,''),(2,'@2x'),(3,'@3x')): sv(disco(168*k),f'{li}{sfx}.png')
rs=A+'android/app/src/main/res/'
for q,k in dict(mdpi=1,hdpi=1.5,xhdpi=2,xxhdpi=3,xxxhdpi=4).items():
    sv(arte(int(48*k),1),rs+f'mipmap-{q}/launcher_icon.png')
    sv(arte(int(108*k),66/108),rs+f'drawable-{q}/ic_launcher_foreground.png')
    sv(disco(int(200*k)),rs+f'drawable-{q}/logo_abertura.png')
sv(arte(1024,.94),A+'logo.png'); sv(arte(1024,66/108),A+'arte/icone-adaptativo.png'); sv(disco(632),A+'assets/images/logo_zapbairro.png')
for n in ('original','mestre'): open(A+f'arte/logo-bolacha-{n}.png','wb').write(open(D+f'/{n}.png','rb').read())
# site e painel
for q in ('site/img','web/client/public/img','painel/public','admin/novo'): sv(disco(480),S+q+'/logo-zapbairro.webp')
sv(arte(512,.94),S+'img/icone-512.png'); sv(arte(180,.94,1),S+'img/apple-touch-icon.png'); sv(arte(180,.94,1),S+'apple-touch-icon.png')
b=io.BytesIO(); disco(96).save(b,'PNG',optimize=True)
open(S+'favicon.svg','w',newline='\n').write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96"><image width="96" height="96" href="data:image/png;base64,'+base64.b64encode(b.getvalue()).decode()+'"/></svg>\n')
disco(64).save(S+'favicon.ico',sizes=[(16,16),(32,32),(48,48)])
# conferencia
C=Image.new('RGB',(1180,760),(70,80,95))
C.paste(m.resize((360,360)),(10,10),m.resize((360,360)))
from PIL import ImageDraw
def masc(im,r):
    n=im.width; k=Image.new('L',(n*4,n*4)); ImageDraw.Draw(k).rounded_rectangle((0,0,n*4-1,n*4-1),r*n*4,fill=255); return k.resize((n,n))
i=Image.open(D+'/appstore-1024.png').resize((240,240)); C.paste(i,(390,10),masc(i,.225))
i=Image.open(D+'/googleplay-512.png').resize((240,240)); C.paste(i,(650,10),masc(i,.2))
fg=Image.open(rs+'drawable-xxxhdpi/ic_launcher_foreground.png'); bg=Image.new('RGB',(432,432),'white'); bg.paste(fg,(0,0),fg); vis=bg.crop((72,72,360,360)).resize((240,240)); C.paste(vis,(910,10),masc(vis,.5))
x=390
for n in (180,120,87,60,40): i=arte(n,.94,1); C.paste(i,(x,270),masc(i,.225)); x+=n+15
x+=10
f=vis.resize((96,96)); C.paste(f,(x,270),masc(f,.5)); x+=110
for n in (48,32,16): i=disco(n); C.paste(i,(x,270),i); x+=n+12
# cabecalho do site, rodape e lateral do painel, abertura
C.paste((255,255,255),(10,470,310,570)); i=disco(72); C.paste(i,(30,484),i); i=disco(60); C.paste(i,(150,490),i)
C.paste((16,24,40),(330,470,560,750)); i=disco(196); C.paste(i,(347,490),i)
C.paste((255,255,255),(580,470,740,750)); i=disco(90); C.paste(i,(615,565),i)
z=m.crop((N-260,N//2-60,N,N//2+60)).crop((140,0,260,120)).resize((280,280),0); C.paste(z,(760,470),z)
C.save(D+'/conferencia.png')
