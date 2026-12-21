#include <cmath>
#include <algorithm>
#include <cstdint>
#include <immintrin.h>
#include <memory>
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
        // A wide blur turns text behind the glass into colour, so the tint can stay translucent.
        int radius=std::clamp(int(std::min(w,h)*.12f+.5f),4,24);
        for(int pass=0;pass<5;++pass){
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

namespace {
// The binary vertical transform only needs the last outside sample in each direction.
// Keep the running distances in 16-bit lanes, capped at cap so a tall column cannot wrap.
template<bool merge>
void glassVertical(const uint32_t* mask, uint16_t* row, uint16_t* running,
                   int width, int cap) noexcept {
    const auto one = _mm_set1_epi16(1);
    const auto limit = _mm_set1_epi16(cap);
    int x = 0;
    for (; x + 8 <= width; x += 8) {
        const auto first = _mm_loadu_si128(reinterpret_cast<const __m128i*>(mask + x));
        const auto second = _mm_loadu_si128(reinterpret_cast<const __m128i*>(mask + x + 4));
        const auto inside = _mm_packs_epi32(_mm_srai_epi32(first, 31), _mm_srai_epi32(second, 31));
        auto* state = reinterpret_cast<__m128i*>(running + x);
        auto* output = reinterpret_cast<__m128i*>(row + x);
        const auto distance = _mm_and_si128(_mm_min_epi16(_mm_add_epi16(_mm_loadu_si128(state), one), limit), inside);
        _mm_storeu_si128(state, distance);
        if constexpr (merge) {
            _mm_storeu_si128(output, _mm_min_epi16(_mm_min_epi16(distance, _mm_loadu_si128(output)), limit));
        } else {
            _mm_storeu_si128(output, distance);
        }
    }
    for (; x < width; ++x) {
        running[x] = (mask[x] >> 31) ? std::min<uint16_t>(running[x] + 1, static_cast<uint16_t>(cap)) : 0;
        if constexpr (merge) {
            row[x] = std::min(row[x], running[x]);
        } else {
            row[x] = running[x];
        }
    }
}

int glassTrailingZeros(unsigned value) noexcept {
#if defined(_MSC_VER)
    unsigned long index = 0;
    _BitScanForward(&index, value);
    return int(index);
#else
    return __builtin_ctz(value);
#endif
}

struct GlassParabola {
    int site;
    int base;
    double start;
};

// Between equal vertical distances, each x already has its own best site in
// that run. Only endpoints facing a higher run can improve another run.
bool glassHorizontal(const uint16_t* row, int* squared, GlassParabola* envelope,
                     int width, int transparentReach) noexcept {
    auto largest = _mm_setzero_si128();
    int x = 0;
    for (; x + 8 <= width; x += 8) {
        const auto distance = _mm_loadu_si128(reinterpret_cast<const __m128i*>(row + x));
        largest = _mm_max_epi16(largest, distance);
        const auto low = _mm_mullo_epi16(distance, distance);
        const auto high = _mm_mulhi_epu16(distance, distance);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(squared + x), _mm_unpacklo_epi16(low, high));
        _mm_storeu_si128(reinterpret_cast<__m128i*>(squared + x + 4), _mm_unpackhi_epi16(low, high));
    }
    largest = _mm_max_epi16(largest, _mm_srli_si128(largest, 8));
    largest = _mm_max_epi16(largest, _mm_srli_si128(largest, 4));
    largest = _mm_max_epi16(largest, _mm_srli_si128(largest, 2));
    int reach = _mm_extract_epi16(largest, 0);
    for (; x < width; ++x) {
        squared[x] = row[x] * row[x];
        reach = std::max(reach, int(row[x]));
    }
    // The horizontal pass can only reduce these distances.
    if (reach <= transparentReach) return false;

    int count = 0;
    auto addSite = [&](int site) {
        const int base = squared[site];
        double start = -width;
        while (count) {
            const auto& previous = envelope[count - 1];
            const int delta = site - previous.site;
            start = 0.5 * (site + previous.site + double(base - previous.base) / delta);
            if (start > previous.start) break;
            --count;
        }
        envelope[count] = {site, base, count > 0 ? start : -double(width)};
        ++count;
    };

    for (int left = 0; left < width;) {
        const int value = row[left];
        const auto lanes = _mm_set1_epi16(value);
        int next = left + 1;
        for (; next + 8 <= width; next += 8) {
            const auto block = _mm_loadu_si128(reinterpret_cast<const __m128i*>(row + next));
            const unsigned different = _mm_movemask_epi8(_mm_cmpeq_epi16(block, lanes)) ^ 0xffff;
            if (different) {
                next += glassTrailingZeros(different) / 2;
                break;
            }
        }
        while (next < width && row[next] == value) ++next;
        const bool useLeft = left > 0 && row[left - 1] > value;
        const bool useRight = next < width && row[next] > value;
        if (useLeft) addSite(left);
        if (useRight && (!useLeft || next - 1 != left)) addSite(next - 1);
        left = next;
    }

    for (int i = 0; i < count; ++i) {
        const auto& best = envelope[i];
        const int start = std::max({0, int(std::ceil(best.start)), best.site - reach + 1});
        const int end = std::min(width, best.site + reach);
        const int stop = i + 1 < count ? std::min(end, int(std::ceil(envelope[i + 1].start))) : end;
        for (int j = start; j < stop; ++j) {
            const int delta = j - best.site;
            squared[j] = std::min(squared[j], best.base + delta * delta);
        }
    }
    return true;
}

struct GlassFalloff {
    float band;
    float blurBand;
    float coreAlpha;
    float tintAlpha;
    float rim;
    int coreSquared;
};

float glassSmooth(float distance, float band) noexcept {
    const float u = std::clamp(distance / band, 0.f, 1.f);
    return u * u * (3.f - 2.f * u);
}

// Interpolate the subpixel offset from 0 at the inside threshold to 0.5
// at full coverage. The original mask coverage still multiplies opacity.
constexpr float glassCoverageOffset = 0.5f / 127.f;
// Using the float just below 0.5 prevents a value just below the first
// half-byte from rounding up. Exact ties still round up in the byte range.
constexpr float glassRoundOffset = 0x1.fffffep-2f;

uint32_t glassRound(float value) noexcept {
    return uint32_t(value + glassRoundOffset);
}

void glassCompositeScalar(const uint8_t* sharp, const uint8_t* blur, const uint32_t* mask,
                          uint32_t* dst, const int* squared, int width,
                          const GlassFalloff& falloff, const float* tint) noexcept {
    for (int x = 0; x < width; ++x) {
        const auto coverage = mask[x] >> 24;
        if (coverage < 128) {
            dst[x] = 0;
            continue;
        }
        const float distance = (std::sqrt(float(squared[x])) - 1.f)
                             + (coverage - 128) * glassCoverageOffset;
        const float m = glassSmooth(distance, falloff.band);
        const float mb = glassSmooth(distance, falloff.blurBand);
        const float opacity = falloff.coreAlpha * m * (float(coverage) / 255.f);
        uint32_t pixel = glassRound(255.f * opacity) << 24;
        for (int channel = 0; channel < 3; ++channel) {
            const int offset = 3 * x + channel;
            float color = sharp[offset] + (blur[offset] - sharp[offset]) * mb;
            color += (tint[channel] - color) * (falloff.tintAlpha * m);
            pixel |= glassRound(color * opacity) << (8 * channel);
        }
        if (falloff.rim > 0.f) {
            // One device pixel of light along the inside of the outline: the first ring of the
            // rasterised fill, so a pixel gets no more than its coverage. It follows the fill,
            // so it fades with the material.
            const float ring = std::clamp(2.f - std::sqrt(float(squared[x])), 0.f, 1.f);
            const float rim = falloff.rim * falloff.coreAlpha * ring * (float(coverage) / 255.f);
            if (rim > 0.f) {
                const float underAlpha = float(pixel >> 24);
                uint32_t lit = glassRound(255.f * rim + underAlpha * (1.f - rim)) << 24;
                for (int channel = 0; channel < 3; ++channel) {
                    const float under = float((pixel >> (8 * channel)) & 255);
                    lit |= glassRound(255.f * rim + under * (1.f - rim)) << (8 * channel);
                }
                pixel = lit;
            }
        }
        dst[x] = pixel;
    }
}

__m128i glassLoadChannel(const uint8_t* pixels, int channel) noexcept {
    return _mm_setr_epi32(pixels[channel], pixels[3 + channel], pixels[6 + channel], pixels[9 + channel]);
}

__m128 glassSmooth4(__m128 distance, __m128 band) noexcept {
    const auto u = _mm_min_ps(_mm_div_ps(distance, band), _mm_set1_ps(1.f));
    return _mm_mul_ps(_mm_mul_ps(u, u), _mm_sub_ps(_mm_set1_ps(3.f), _mm_add_ps(u, u)));
}

__m128i glassRound4(__m128 value) noexcept {
    return _mm_cvttps_epi32(_mm_add_ps(value, _mm_set1_ps(glassRoundOffset)));
}

__m128i glassChannel4(__m128i sharp, __m128i blur, __m128 mb, __m128 tint, __m128 tintAmount,
                      __m128 opacity) noexcept {
    const auto s = _mm_cvtepi32_ps(sharp), b = _mm_cvtepi32_ps(blur);
    auto c = _mm_add_ps(s, _mm_mul_ps(_mm_sub_ps(b, s), mb));
    c = _mm_add_ps(c, _mm_mul_ps(_mm_sub_ps(tint, c), tintAmount));
    return glassRound4(_mm_mul_ps(c, opacity));
}

// Four pixels per step. SSE2 is the x64 baseline, so this compiles for every x64 compiler
// and CPU without a per-function target or a runtime check.
void glassComposite4(const uint8_t* sharp, const uint8_t* blur, const uint32_t* mask,
                     uint32_t* dst, const int* squared, int width,
                     const GlassFalloff& falloff, const float* tint) noexcept {
    const auto zero = _mm_setzero_si128();
    const auto one = _mm_set1_ps(1.f);
    const auto maxByte = _mm_set1_ps(255.f);
    const auto alpha = _mm_set1_ps(falloff.coreAlpha);
    const auto band = _mm_set1_ps(falloff.band);
    const auto blurBand = _mm_set1_ps(falloff.blurBand);
    const auto tintAlpha = _mm_set1_ps(falloff.tintAlpha);
    const auto tintB = _mm_set1_ps(tint[0]);
    const auto tintG = _mm_set1_ps(tint[1]);
    const auto tintR = _mm_set1_ps(tint[2]);
    const auto rimAlpha = _mm_set1_ps(falloff.rim * falloff.coreAlpha);
    // Rounded panels often share one distance across much of a scanline. Reuse the centre's
    // weights for fully covered blocks at that distance or deeper in the core.
    const int centreSquared = squared[width / 2];
    const float centreDistance = (std::sqrt(float(centreSquared)) - 1.f) + 0.5f;
    const float centreOpacityWeight = glassSmooth(centreDistance, falloff.band);
    const float centreBlurWeight = glassSmooth(centreDistance, falloff.blurBand);
    const float centreOpacity = falloff.coreAlpha * centreOpacityWeight;
    const bool useCore = centreSquared >= falloff.coreSquared;
    const auto comparison = _mm_set1_epi32(useCore ? falloff.coreSquared - 1 : centreSquared);
    const auto uniformOpacity = _mm_set1_ps(centreOpacity);
    const auto uniformTint = _mm_set1_ps(falloff.tintAlpha * centreOpacityWeight);
    const auto uniformBlur = _mm_set1_ps(centreBlurWeight);
    const auto columnAlpha = _mm_set1_epi32(glassRound(255.f * centreOpacity) << 24);
    // The rim of a uniform block is uniform too: it is lit where the block sits on the outline.
    const float centreRim = falloff.rim * falloff.coreAlpha
                         * std::clamp(2.f - std::sqrt(float(centreSquared)), 0.f, 1.f);
    const auto uniformRim = _mm_set1_ps(centreRim);
    // Blended over the rounded alpha byte, like every other path.
    const auto columnAlphaLit = _mm_set1_epi32(
        glassRound(255.f * centreRim + glassRound(255.f * centreOpacity) * (1.f - centreRim)) << 24);
    const auto full = _mm_set1_epi32(255);
    int x = 0;
    for (; x + 4 <= width; x += 4) {
        const auto maskPixels = _mm_loadu_si128(reinterpret_cast<const __m128i*>(mask + x));
        auto* output = reinterpret_cast<__m128i*>(dst + x);
        if (_mm_movemask_ps(_mm_castsi128_ps(maskPixels)) == 0) {
            _mm_storeu_si128(output, zero);
            continue;
        }
        const auto cov = _mm_srli_epi32(maskPixels, 24);
        const auto squaredLanes = _mm_loadu_si128(reinterpret_cast<const __m128i*>(squared + x));
        const auto uniformWeights = useCore ? _mm_cmpgt_epi32(squaredLanes, comparison)
                                            : _mm_cmpeq_epi32(squaredLanes, comparison);
        const auto opaque = _mm_cmpeq_epi32(cov, full);
        if (_mm_movemask_ps(_mm_castsi128_ps(_mm_and_si128(uniformWeights, opaque))) == 15) {
            const auto blurredB = glassLoadChannel(blur + 3 * x, 0);
            const auto blurredG = glassLoadChannel(blur + 3 * x, 1);
            const auto blurredR = glassLoadChannel(blur + 3 * x, 2);
            const auto blue = glassChannel4(blurredB, blurredB, one, tintB, uniformTint, uniformOpacity);
            const auto green = glassChannel4(blurredG, blurredG, one, tintG, uniformTint, uniformOpacity);
            const auto red = glassChannel4(blurredR, blurredR, one, tintR, uniformTint, uniformOpacity);
            const auto blurred = _mm_or_si128(_mm_or_si128(blue, _mm_slli_epi32(green, 8)), _mm_slli_epi32(red, 16));
            __m128i pixel;
            if (centreBlurWeight == 1.f)
                pixel = blurred;
            else {
                const auto originalB = glassLoadChannel(sharp + 3 * x, 0);
                const auto originalG = glassLoadChannel(sharp + 3 * x, 1);
                const auto originalR = glassLoadChannel(sharp + 3 * x, 2);
                const auto b2 = glassChannel4(originalB, blurredB, uniformBlur, tintB, uniformTint, uniformOpacity);
                const auto g2 = glassChannel4(originalG, blurredG, uniformBlur, tintG, uniformTint, uniformOpacity);
                const auto r2 = glassChannel4(originalR, blurredR, uniformBlur, tintR, uniformTint, uniformOpacity);
                pixel = _mm_or_si128(_mm_or_si128(b2, _mm_slli_epi32(g2, 8)), _mm_slli_epi32(r2, 16));
            }
            if (centreRim > 0.f) {
                const auto under = _mm_sub_ps(one, uniformRim);
                auto lit = [&](const __m128i& channel) {
                    return glassRound4(_mm_add_ps(_mm_mul_ps(uniformRim, maxByte),
                        _mm_mul_ps(_mm_cvtepi32_ps(channel), under)));
                };
                const auto byteMask = _mm_set1_epi32(0xFF);
                pixel = _mm_or_si128(columnAlphaLit,
                    _mm_or_si128(_mm_or_si128(lit(_mm_and_si128(pixel, byteMask)),
                        _mm_slli_epi32(lit(_mm_and_si128(_mm_srli_epi32(pixel, 8), byteMask)), 8)),
                        _mm_slli_epi32(lit(_mm_and_si128(_mm_srli_epi32(pixel, 16), byteMask)), 16)));
            } else {
                pixel = _mm_or_si128(columnAlpha, pixel);
            }
            _mm_storeu_si128(output, pixel);
            continue;
        }
        const auto covOffset = _mm_mul_ps(_mm_cvtepi32_ps(_mm_sub_epi32(cov, _mm_set1_epi32(128))),
            _mm_set1_ps(glassCoverageOffset));
        const auto distance = _mm_max_ps(_mm_setzero_ps(),
            _mm_add_ps(_mm_sub_ps(_mm_sqrt_ps(_mm_cvtepi32_ps(squaredLanes)), one), covOffset));
        const auto m = glassSmooth4(distance, band);
        const auto mb = glassSmooth4(distance, blurBand);
        const auto opacity = _mm_mul_ps(_mm_mul_ps(alpha, m), _mm_div_ps(_mm_cvtepi32_ps(cov), maxByte));
        const auto tintAmount = _mm_mul_ps(tintAlpha, m);
        const auto originalB = glassLoadChannel(sharp + 3 * x, 0);
        const auto originalG = glassLoadChannel(sharp + 3 * x, 1);
        const auto originalR = glassLoadChannel(sharp + 3 * x, 2);
        const auto blurredB = glassLoadChannel(blur + 3 * x, 0);
        const auto blurredG = glassLoadChannel(blur + 3 * x, 1);
        const auto blurredR = glassLoadChannel(blur + 3 * x, 2);
        const auto blue = glassChannel4(originalB, blurredB, mb, tintB, tintAmount, opacity);
        const auto green = glassChannel4(originalG, blurredG, mb, tintG, tintAmount, opacity);
        const auto red = glassChannel4(originalR, blurredR, mb, tintR, tintAmount, opacity);
        const auto pixelAlpha = _mm_slli_epi32(glassRound4(_mm_mul_ps(maxByte, opacity)), 24);
        auto pixel = _mm_or_si128(pixelAlpha,
            _mm_or_si128(_mm_or_si128(blue, _mm_slli_epi32(green, 8)), _mm_slli_epi32(red, 16)));
        if (falloff.rim > 0.f) {
            // One device pixel of light along the inside of the outline, the first ring of the
            // rasterised fill, laid over the glass. Blocks a pixel or more inside skip the blend.
            const auto root = _mm_sqrt_ps(_mm_cvtepi32_ps(squaredLanes));
            const auto ring = _mm_min_ps(one, _mm_max_ps(_mm_setzero_ps(), _mm_sub_ps(_mm_set1_ps(2.f), root)));
            if (_mm_movemask_ps(_mm_cmpgt_ps(ring, _mm_setzero_ps())) != 0) {
                const auto rim = _mm_mul_ps(_mm_mul_ps(rimAlpha, ring), _mm_div_ps(_mm_cvtepi32_ps(cov), maxByte));
                const auto under = _mm_sub_ps(one, rim);
                const auto underAlpha = glassRound4(_mm_mul_ps(maxByte, opacity));
                auto lit = [&](const __m128i& channel) {
                    return glassRound4(_mm_add_ps(_mm_mul_ps(rim, maxByte),
                        _mm_mul_ps(_mm_cvtepi32_ps(channel), under)));
                };
                pixel = _mm_or_si128(_mm_slli_epi32(glassRound4(_mm_add_ps(_mm_mul_ps(rim, maxByte),
                    _mm_mul_ps(_mm_cvtepi32_ps(underAlpha), under))), 24),
                    _mm_or_si128(_mm_or_si128(lit(blue), _mm_slli_epi32(lit(green), 8)), _mm_slli_epi32(lit(red), 16)));
            }
        }
        const auto inside = _mm_srai_epi32(maskPixels, 31);
        _mm_storeu_si128(output, _mm_and_si128(pixel, inside));
    }
    glassCompositeScalar(sharp + 3 * x, blur + 3 * x, mask + x, dst + x, squared + x, width - x, falloff, tint);
}
}

extern "C" __declspec(dllexport) int GradientGlass(
    const uint8_t* sharp, int sharpStride, const uint8_t* blur, int blurStride,
    const uint32_t* mask, int maskStride, uint32_t* dst, int dstStride,
    int w, int h, float band, float blurBias, float coreAlpha, float tintAlpha,
    unsigned tintTop, unsigned tintBot, float rimAlpha) noexcept {
    if (!sharp || !blur || !mask || !dst || w < 1 || h < 1 || w > 16384 || h > 16384 ||
        w * h > 16000000 || sharpStride < 3 * w || blurStride < 3 * w ||
        maskStride < w || dstStride < w) return 0;

    // Number first makes NaNs use the same lower bound as negative infinity.
    band = std::min(std::max(1.f, band), 4096.f);
    blurBias = std::min(std::max(0.05f, blurBias), 4.f);
    coreAlpha = std::min(std::max(0.f, coreAlpha), 1.f);
    tintAlpha = std::min(std::max(0.f, tintAlpha), 1.f);
    rimAlpha = std::min(std::max(0.f, rimAlpha), 1.f);
    // The frost can rise later than the opacity (blurBias above one), so the distances that
    // saturate both smoothsteps reach one frost band in, and cap has to cover that too.
    const double frostRadius = double(band) * std::max(1.f, blurBias) + 0.5;
    const GlassFalloff falloff{band, band * blurBias, coreAlpha, tintAlpha, rimAlpha,
                               int(std::ceil(frostRadius * frostRadius))};
    const int cap = int(std::ceil(frostRadius + 0.5));
    int transparentReach = 0;
    int firstVisible = cap + 1;
    while (firstVisible - transparentReach > 1) {
        const int middle = (transparentReach + firstVisible) / 2;
        // The rim lights the first ring on its own, so a row can be visible through the rim while
        // its glass already rounds to nothing.
        const float maxOpacity = coreAlpha * std::max(glassSmooth(middle - 0.5f, band), rimAlpha);
        if (glassRound(255.f * maxOpacity) == 0) transparentReach = middle;
        else firstVisible = middle;
    }

    try {
        std::unique_ptr<uint16_t[]> vertical(new uint16_t[w * h]);
        std::unique_ptr<uint16_t[]> running(new uint16_t[w]);
        std::unique_ptr<int[]> squared(new int[w]);
        std::unique_ptr<GlassParabola[]> envelope(new GlassParabola[w]);
        const auto composite = glassComposite4;
        std::fill_n(running.get(), w, cap);
        for (int y = 0; y < h; ++y) {
            glassVertical<false>(mask + size_t(y) * maskStride, vertical.get() + y * w,
                                 running.get(), w, cap);
        }
        std::fill_n(running.get(), w, cap);
        for (int y = h - 1; y >= 0; --y) {
            const auto* maskRow = mask + size_t(y) * maskStride;
            auto* row = vertical.get() + y * w;
            glassVertical<true>(maskRow, row, running.get(), w, cap);
            auto* destination = dst + size_t(y) * dstStride;
            if (!glassHorizontal(row, squared.get(), envelope.get(), w, transparentReach)) {
                std::fill_n(destination, w, uint32_t(0));
                continue;
            }

            const float t = float(y) / std::max(1, h - 1);
            float tint[3];
            for (int channel = 0; channel < 3; ++channel) {
                const float top = (tintTop >> (8 * channel)) & 255;
                const float bottom = (tintBot >> (8 * channel)) & 255;
                tint[channel] = top + (bottom - top) * t;
            }
            composite(sharp + size_t(y) * sharpStride, blur + size_t(y) * blurStride, maskRow,
                      destination, squared.get(), w, falloff, tint);
        }
        return 1;
    } catch (...) {
        return 0;
    }
}
