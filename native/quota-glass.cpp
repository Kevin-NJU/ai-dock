#include <cmath>
#include <algorithm>
#include <cstdint>
namespace {
constexpr double rad=0.017453292519943295, tau=360*rad;
double sat(double x){return std::clamp(x,0.,1.);}
double sq(double x){return x*x;}
double lobe(double x){x=sat(x); x*=x; x*=x; return x*x;}
struct V {
    double x,y;
    V operator-(V b)const{return {x-b.x,y-b.y};}
    V operator*(double k)const{return {x*k,y*k};}
    double len()const{return sqrt(x*x+y*y);}
    double dot(V b)const{return x*b.x+y*b.y;}
};
V polar(double a){return {cos(a),sin(a)};}
// At each split the two endpoint tangents share the line perpendicular
// to the split radius. Blend the log-radius slope smoothly into the circular body.
struct Rail {
    double r,a,span,gap;
    // Only the two blends need projection. Sample once per frame rather than
    // evaluating three trigonometric functions for every pixel and iteration.
    static constexpr int N=160;
    V nodes[2][N+1];
    Rail(double radius,double start,double length,double cut):r(radius),a(start),span(length),gap(cut){
        if(gap)for(int i=0;i<=N;i++){
            double t=.74*i/N;
            nodes[0][i]=point(t);
            nodes[1][i]=point(span-t);
        }
    }
    double radius(double t)const{
        // Integrated reversed smoothstep. At the join the correction and
        // its first three derivatives vanish, so curvature never steps.
        constexpr double L=.69;
        double u=sat(std::min(t,span-t)/L), w=1-u;
        return r*exp(-L*tan(gap)*sq(sq(w))*(.4+.6*u));
    }
    V point(double t)const{return polar(a+t)*radius(t);}
    V tangent(double t)const{
        V delta=point(std::min(t+.0001,span))-point(std::max(0.,t-.0001));
        return delta*(1/delta.len());
    }
};
struct Arc {
    const Rail& rail;
    double a,b;
    V left,right;
    Arc(const Rail& l,double a,double b):rail(l),a(a),b(b),left(l.point(a)),right(l.point(b)){}
    V offset(V p,V radial,double t)const{
        if(t>=a && t<=b && (!rail.gap || std::min(t,rail.span-t)>.72))return radial;
        V u=p-left,v=p-right;
        if(!rail.gap)return u.dot(u)<v.dot(v)?u:v;
        if(t>rail.span)t=tau-t < t-rail.span ? 0 : rail.span;
        if(std::min(t,rail.span-t)>.72 || t<a-.06 || t>b+.06 || a>.74 && t<.74 || b<rail.span-.74 && t>rail.span-.74)
            return u.dot(u)<v.dot(v)?u:v;
        bool rightSide=t>rail.span/2;
        double lo=rightSide?rail.span-b:a, hi=rightSide?rail.span-a:b;
        double d=rightSide?rail.span-t:t;
        const V* points=rail.nodes[rightSide];
        constexpr double factor=Rail::N/.74;
        V result{};
        for(int i=0;i<3;i++){
            int idx=std::clamp(int(d*factor),0,Rail::N-1);
            V step=points[idx+1]-points[idx], delta=p-points[idx];
            double next=(idx+delta.dot(step)/step.dot(step))/factor;
            d=std::clamp(next,lo,hi);
            result=delta-step*(d*factor-idx);
            if(d*factor>=idx && d*factor<=idx+1)break;
        }
        return result;
    }
};
}
extern "C" __declspec(dllexport) void RenderTube(uint32_t* dst,int n,double r,double width,
    double scale,double start,double sweep,double progress,unsigned color,double opacity,
    double lx,double ly,double ms,double behind,double gap,double tick,double strength,double wall){
    const double h=width*.5, inner=h-(wall>0?wall:2.075*scale), dir=sweep<0?-1:1;
    if(!dst || n<1 || r<=h || inner<=0)return;
    const double span=fabs(sweep)*rad, a=start*rad*dir;
    const double pad=span>=tau-.001?0:std::min(span*.25,.6*scale/r);
    const double end=pad+sat(progress)*(span-2*pad);
    Rail rail{r,a,span,gap*rad};
    Arc tube(rail,0,span), fluid(rail,pad,end);
    // A superellipse end: above n=2 the curve carries zero curvature where it meets the straight
    // wall, so the round cap no longer jumps from the wall's zero curvature to 1/h. The same
    // field drives shading and coverage, so the outline and the light stay in step. The liquid
    // end reaches inner+pad*r past its own tip, which keeps the end face one wall from the tube's.
    const double cornerN=2.5;
    auto capDist=[&](V p,V radial,const Arc& arc,double half,double reach)->double{
        const bool atRight=(p-arc.right).len()<(p-arc.left).len();
        const V anchor=atRight?arc.right:arc.left, out=atRight?rail.tangent(arc.b):rail.tangent(arc.a)*-1.;
        const double along=std::max(0.,(p-anchor).dot(out));
        const double shape=std::pow(along/reach,cornerN)+std::pow(fabs(radial.len())/half,cornerN);
        return std::pow(shape,1.0/cornerN)*half;
    };
    V mark=rail.point(tick*span), tangent=rail.tangent(tick*span);
    V normal={tangent.y,-tangent.x};
    V light={-lx,-ly*dir}; light=light*(1/std::max(.01,light.len()));
    const double glint=pad+(end-pad)*(.5-.29*cos(tau*ms/6200));
    const double tint[]={double(color&255),double(color>>8&255),double(color>>16&255)};
    for(int y=0;y<n;y++)for(int x=0;x<n;x++){
        V p={x+.5-n*.5,(y+.5-n*.5)*dir};
        double d=p.len();
        if(fabs(d-r)>h+4*scale)continue;
        double t=atan2(p.y,p.x)-a;
        t-=tau*std::floor(t/tau);
        // No tube, cap or collar can extend farther than this angle.
        if(t>span && std::min(t-span,tau-t)*r>width+4*scale)continue;
        V radial=p*((d-r)/d);
        V q=tube.offset(p,radial,t);
        double dist=q.len(), cover=sat(h+.5-dist);
        if(t>span){ dist=capDist(p,radial,tube,h,h); cover=sat(h+.5-dist); }
        // A polished sleeve wraps the cylindrical surface, with a dark gasket.
        double sleeve=0, silver=0;
        if(strength>0 && fabs(p.x-mark.x)<h+4*scale && fabs(p.y-mark.y)<h+4*scale){
            V local=p-mark;
            double across=local.dot(normal)/(h+1.25*scale);
            double crown=sqrt(sat(1-across*across));
            double along=local.dot(tangent)/scale - (crown-.65)*2.05;
            double edge=std::max(fabs(along)-1.65,(fabs(across)-1)*(h/scale+1.25));
            sleeve=sat(.5-edge*scale)*strength;
            silver=(.34+.55*crown+.38*lobe(1-sq((across+.43)*1.55)))
                *(.28+.72*sat((1.42-fabs(along+.09))*2.6));
        }
        if(!cover && !sleeve)continue;
        V u=progress>.001 && (t<=end+.15 || tau-t<.5) ? fluid.offset(p,radial,t) : p-fluid.right;
        double f=u.len(), fill=progress>.001?sat(inner+.5-f):0;
        if(progress>.001 && span<tau-.001 && (t>end || t<pad)){
            f=capDist(p,radial,fluid,inner,inner);
            fill=sat(inner+.5-f);
        }
        double z=sqrt(sat(1-sq(dist/h))), nd=q.dot(light)/h;
        double edge=sq(1-z), reflection=lobe(.82*z+.572*nd);
        double bounce=lobe(.54*z-.84*nd);
        double glass=.23+.40*edge+.33*reflection+.22*bounce;
        double depth=sqrt(sat(1-sq(f/inner))), nl=u.dot(light)/inner;
        double gleam=lobe(.87*depth+.49*nl);
        double tip=span>=tau-.001 && progress>=.99999?0:sat((p-fluid.right).len()/inner);
        double bead=(1-tip*tip)*.38;
        double moving=end-pad>.38?.58*sq(sat(1-sq((t-glint)/((end-pad)*.17)))):0;
        double liquid=.20+.69*depth*depth+.07*gleam+bead*.20;
        double alpha=glass+(1-glass)*fill*liquid;
        alpha+=(1-alpha)*moving*fill;
        double A=255*sat(alpha*cover*opacity*(1-.10*behind));
        double metal=255*sleeve*opacity;
        unsigned out=unsigned(A*(1-sleeve)+metal+.5)<<24;
        for(int k=0;k<3;k++){
            double wall=(85-8*k)+122*reflection+89*bounce+77*edge+18*nd;
            double base=tint[k]*(.68+.31*depth+.24*nl);
            double shine=sat(.38*gleam*gleam+.16*reflection+bead+.32*moving);
            double c=base+(255-base)*shine;
            double value=wall+(c-wall)*fill*sat(.66+.55*depth);
            out|=unsigned(sat(value/255)*A*(1-sleeve)+metal*sat(silver*(1-.04*k))+.5)<<(8*k);
        }
        dst[y*n+x]=out;
    }
}


#include <vector>
namespace {
// Four separable running averages approximate a Gaussian. Reflect at the
// boundaries so a bright glyph touching an edge cannot smear into a stripe.
struct GlassRGB {
    float b,g,r;
    GlassRGB operator+(GlassRGB v)const{return {b+v.b,g+v.g,r+v.r};}
    GlassRGB operator-(GlassRGB v)const{return {b-v.b,g-v.g,r-v.r};}
    GlassRGB operator*(float t)const{return {b*t,g*t,r*t};}
};
void diffuse(const GlassRGB* src,GlassRGB* out,int len,int count,int step,int advance,int radius){
    radius=std::min(radius,len-1);
    float inv=1.f/(2*radius+1);
    for(int row=0;row<count;++row,src+=advance,out+=advance){
        GlassRGB sum=src[0];
        for(int k=1;k<=radius;++k) sum=sum+src[k*step]*2.f;
        out[0]=sum*inv;
        for(int x=1;x<len;++x){
            int leave=std::abs(x-1-radius), enter=x+radius;
            if(enter>=len) enter=2*len-2-enter;
            sum=sum+(src[enter*step]-src[leave*step]);
            out[x*step]=sum*inv;
        }
    }
}
struct GlassAxis {int i; float f;};
std::vector<GlassAxis> glassAxis(int size,int n,float band){
    std::vector<GlassAxis> table(size);
    for(int i=0;i<size;++i){
        float d=std::min(i,size-1-i)+.5f;
        float t=std::max(0.f,1-d/band);
        // Subtle inward refraction confined to the curved lip.
        float coord=i+.5f+(2*i<size?1:-1)*band*.27f*t*t;
        float u=std::clamp(coord*n/size-.5f,0.f,float(n-1));
        int left=std::min(int(u),n-2);
        table[i]={left,u-left};
    }
    return table;
}
}
// Top-down BGR24 DIBs, rows aligned to four bytes. No frame-to-frame history.
extern "C" __declspec(dllexport) int DiffuseGlass(const uint8_t* src,int w,int h,uint8_t* dst,int W,int H) noexcept {
    if(!src || !dst || w<2 || h<2 || W<8 || H<8 || W>16384 || H>16384 || w>W || h>H || w*h>16000000) return 0;
    try {
        std::vector<GlassRGB> a(w*h),tmp(w*h);
        for(int y=0;y<h;++y){
            auto p=src+y*((w*3+3)&~3);
            for(int x=0;x<w;++x,p+=3) a[y*w+x]={float(p[0]),float(p[1]),float(p[2])};
        }
        int radius=std::clamp(int(std::min(w,h)*.095f+.5f),3,18);
        for(int pass=0;pass<4;++pass){
            diffuse(a.data(),tmp.data(),w,h,1,w,radius);
            diffuse(tmp.data(),a.data(),h,w,w,1,radius);
        }
        float band=std::min(32.f,.16f*std::min(W,H));
        auto xs=glassAxis(W,w,band),ys=glassAxis(H,h,band);
        auto byte=[](float v){return uint8_t(std::clamp(v+.5f,0.f,255.f));};
        for(int y=0;y<H;++y){
            auto p=dst+y*((W*3+3)&~3);
            auto top=a.data()+ys[y].i*w;
            for(int x=0;x<W;++x,p+=3){
                auto q=top+xs[x].i;
                auto u=q[0]+(q[1]-q[0])*xs[x].f;
                auto v=q[w]+(q[w+1]-q[w])*xs[x].f;
                auto c=u+(v-u)*ys[y].f;
                // Recover chroma lost to diffusion, keeping neutral text neutral.
                float lum=.0722f*c.b+.7152f*c.g+.2126f*c.r;
                p[0]=byte(c.b+.36f*(c.b-lum));
                p[1]=byte(c.g+.36f*(c.g-lum));
                p[2]=byte(c.r+.36f*(c.r-lum));
            }
        }
        return 1;
    }catch(...){return 0;}
}
