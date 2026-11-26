import numpy as np

ID = "ups_ilustrado"
NAME = "UPS ilustrado"
DESCRIPTION = (
    "Gauss 3×3, Sobel, paleta azul/amarillo y banda tipográfica UPS; composición GPU."
)
PARAMETERS = {"edge_strength": {"default": 1.5, "min": 0.2, "max": 4}}


def execute(engine, image, params, threads):
    gaussian = np.array([[1, 2, 1], [2, 4, 2], [1, 2, 1]], np.float32) / 16
    return engine.institutional(
        image, gaussian, float(params["edge_strength"]), threads
    )


# Kernels específicos del efecto: el resto usa la convolución común.
CUDA_SOURCE = r"""__global__ void sobel(const float *a,float *b,int w,int h){
    size_t i=(size_t)blockIdx.x*blockDim.x+threadIdx.x;
    if(i>=(size_t)w*h)return;
    int y=i/w,x=i%w;
    const int kx[9]={-1,0,1,-2,0,2,-1,0,1},ky[9]={-1,-2,-1,0,0,0,1,2,1};
    for(int c=0;c<3;c++){
        float gx=0,gy=0;
        for(int dy=-1;dy<=1;dy++)for(int dx=-1;dx<=1;dx++){
            int yy=y-dy,xx=x-dx;
            if(yy>=0&&yy<h&&xx>=0&&xx<w){float v=a[3*((size_t)yy*w+xx)+c];int q=(dy+1)*3+dx+1;gx+=v*kx[q];gy+=v*ky[q];}
        }
        b[3*i+c]=sqrtf(gx*gx+gy*gy);
    }
}
__device__ int glyph(int c,int row){
    const int u[7]={17,17,17,17,17,17,14},p[7]={30,17,17,30,16,16,16},s[7]={15,16,16,14,1,1,30};
    return c==0?u[row]:(c==1?p[row]:s[row]);
}
__global__ void ups(const float *a,const float *edge,float *rgb,int w,int h,float strength){
    size_t i=(size_t)blockIdx.x*blockDim.x+threadIdx.x;
    if(i>=(size_t)w*h)return;
    int x=i%w,y=i/w;
    // Cuantización por canal y tinte azul/amarillo; no hay conversión a gris.
    for(int c=0;c<3;c++){
        float q=floorf(fminf(1.f,fmaxf(0.f,a[3*i+c]/255.f))*4.f)/4.f;
        float ink=1.f-fminf(.9f,edge[3*i+c]*strength/255.f);
        float v=c==0?12.f+231.f*q:(c==1?48.f+150.f*q:100.f+100.f*q);
        rgb[3*i+c]=v*ink;
    }
    int band=max(1,h/8),scale=max(1,min(w/24,band/9));
    if(y>=h-band){float r=12,g=48,b=100;
        int xx=x-scale,yy=y-(h-band+(band-7*scale)/2);
        if(xx>=0&&yy>=0&&yy<7*scale){int cell=xx/(6*scale),col=(xx/scale)%6;
            if(cell<3&&col<5&&(glyph(cell,yy/scale)&(1<<(4-col)))){r=243;g=198;b=37;}}
        if(y>=h-max(1,scale)){r=243;g=198;b=37;}
        rgb[3*i]=r;rgb[3*i+1]=g;rgb[3*i+2]=b;
    }
}
"""
