#include <stddef.h>
// RGB intercalado: un hilo calcula un píxel y sus tres canales independientes.
// Convolución matemática I(y-dy,x-dx,c)*K(dy,dx); extensión con ceros.
__global__ void convolution(const float *a,float *b,const float *k,int w,int h,int n) {
    size_t i=(size_t)blockIdx.x*blockDim.x+threadIdx.x;
    if(i>=(size_t)w*h)return;
    int y=i/w,x=i%w,r=n/2;
    for(int c=0;c<3;c++){
        float s=0;
        for(int dy=-r;dy<=r;dy++)for(int dx=-r;dx<=r;dx++){
            int yy=y-dy,xx=x-dx;
            if(yy>=0&&yy<h&&xx>=0&&xx<w)s+=a[3*((size_t)yy*w+xx)+c]*k[(dy+r)*n+dx+r];
        }
        b[3*i+c]=s;
    }
}
