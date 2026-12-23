#pragma once
#include <vector>
#include <cmath>
#include <algorithm>
#include <cstdint>
#include <array>
#include <stdexcept>
#include <numeric>

namespace hmvision {
using namespace std;
struct Point { float x,y; };
struct Board {
  int size=0;
  vector<Point> grid;
  vector<int> cells;
};
struct Image {
  int w,h;
  const uint8_t *rgb;
  const uint8_t *pixel(int x,int y) const {
    return rgb+4*(clamp(y,0,h-1)*w+clamp(x,0,w-1));
  }
};

// HMGO patch network. Normalize against the exposed board between lines.
constexpr size_t weightCount=484*40+40+40*3+3;
struct Classifier {
  const float *params;
  float base=160,warmth=70;
  static float median(vector<float>& a){
    auto mid=a.begin()+a.size()/2;
    nth_element(a.begin(),mid,a.end());
    return *mid;
  }
  void calibrate(const Image &img,const Board &board){
    vector<float> light,warm;
    const auto &pts=board.grid;
    const int n=board.size;
    for(int i=0;i<n*(n-1);i++){
      if(i%n==n-1) continue;
      auto a=pts[i],b=pts[i+n+1];
      auto c=img.pixel(lround((a.x+b.x)/2),lround((a.y+b.y)/2));
      light.push_back((c[0]+2*c[1]+c[2])*.25f);
      warm.push_back(c[0]-c[2]);
    }
    base=median(light);
    warmth=median(warm);
  }
  int confirmations=0;
  int classify(const Image& img,Point p,Point dx,Point dy){
    const float *w=params;
    float hidden[40]={};
    for(int y=-5;y<=5;y++) for(int x=-5;x<=5;x++){
      const auto *c=img.pixel(lround(p.x+(x*dx.x+y*dy.x)*.1f),
                              lround(p.y+(x*dx.y+y*dy.y)*.1f));
      float l=(c[0]+2*c[1]+c[2])*.25f,s=c[0]-c[2];
      for(float f:{l/128-1,(l-base)/100,s/100,(s-warmth)/80}){
        for(int k=0;k<40;k++) hidden[k]+=f*w[k];
        w+=40;
      }
    }
    float logits[3]={};
    for(int k=0;k<40;k++){
      float h=max(0.f,hidden[k]+w[k]);
      for(int j=0;j<3;j++) logits[j]+=h*w[40+k*3+j];
    }
    for(int j=0;j<3;j++) logits[j]+=w[160+j];
    int prediction=int(max_element(logits,logits+3)-logits);
    // Ignore move numbers, highlights and the last-move symbol. Measure
    // mid-radius colors inside the stone, away from its center and rim.
    auto sample=[&](float u,float v){
      return img.pixel(lround(p.x+u*dx.x+v*dy.x),lround(p.y+u*dx.y+v*dy.y));
    };
    auto gray=[&](float u,float v){
      auto c=sample(u,v);
      return (c[0]+2*c[1]+c[2])*.25f;
    };
    float luma[81],temperature[81],blue[81];
    int count=0;
    for(int y=-4;y<=4;y++) for(int x=-4;x<=4;x++){
      int r=x*x+y*y;
      if(r<4 || r>16) continue;
      auto c=sample(.09f*x,.09f*y);
      luma[count]=(c[0]+2*c[1]+c[2])*.25f;
      temperature[count]=c[0]-c[2];
      blue[count++]=c[2];
    }
    auto quant=[&](float *v,int k){
      nth_element(v,v+k,v+count);
      return v[k];
    };
    float light=quant(luma,count/2),warm=quant(temperature,count/2);
    float center=255;
    for(int x=-2;x<=2;x++) for(int y=-2;y<=2;y++)
      center=min(center,gray(.04f*x,.04f*y));
    // An exposed crossing has ink in two directions. Sample both sides
    // so that the test works at the corners and next to shifted stones.
    auto ridge=[&](int x,int y){
      auto stripe=[&](float t){
        float sum=0;
        for(float s:{.095f,.165f,.235f}) sum+=gray(x*s+y*t,y*s+x*t);
        return sum/3;
      };
      float value=0;
      for(int i=-2;i<=2;i++){
        float t=.045f*i;
        value=max(value,min(stripe(t-.13f),stripe(t+.13f))-stripe(t));
      }
      return value;
    };
    bool cross=center<.86f*base && min(max(ridge(1,0),ridge(-1,0)),max(ridge(0,1),ridge(0,-1)))>.055f*base;
    // A dark wooden shadow often crosses the grid, while a displaced
    // black stone still covers a large neutral-dark area around the point.
    int dark=0,bright=0,area=0;
    for(int y=-5;y<=5;y++) for(int x=-5;x<=5;x++){
      if(x*x+y*y>25) continue;
      const auto *c=sample(x*.085f,y*.085f);
      float l=(c[0]+2*c[1]+c[2])*.25f,s=c[0]-c[2];
      if(l<base*.55f && s<max(8.f,warmth*.32f)) dark++;
      if(l>base*.8f && s<max(10.f,warmth*.45f)) bright++;
      area++;
    }
    if(dark>area*.35f && bright<area*.31f) prediction=1;
    else if(dark<area*.2f && warm>warmth*.38f && cross && light<base*.72f) prediction=0;
    else if(warmth<base*.20f && light>base*.63f && light<base*1.21f && center<light*(light<base*1.05f?.96f:.88f)) prediction=0;
    else if(light<base*.45f && warm<warmth*.6f) prediction=1;
    else if(prediction==1 && light>base*.54f && warm<warmth*.5f &&
            quant(luma,count*17/20)>base*.9f) prediction=2;
    else if(!prediction && !cross && center>base*.54f && warmth>20 && light>base*.7f &&
            quant(temperature,count/5)<warmth*.45f && warm<warmth*.86f &&
            quant(blue,count*3/4)>base-.3f*warmth) prediction=2;
    float low=255,high=0;
    for(float u:{-.19f,.19f}) for(float v:{-.19f,.19f}){
      float l=gray(u,v);
      low=min(low,l);high=max(high,l);
    }
    bool supported=prediction==1 ? light<base*.68f :
      prediction==2 ? (light>base*1.16f || (warmth>15 && warm<warmth*.65f && light>base*.6f)) : (cross && high-low<.42f*base);
    if(supported) confirmations++;
    return prediction;
  }
};

struct Line { float at=0,slope=0,score=0; };
struct Family { vector<Line> lines; float quality=0; };
// Fit a single projective sequence to the line centers, then a line pencil
// to the angles. A spurious short line must not bend an entire row of cells.
inline void regularize(Family& f){
  auto &lines=f.lines;
  const int n=int(lines.size());
  if(!n) return;
  const double lo=lines.front().at,span=lines.back().at-lo;
  if(span<=0) return;
  double m[3][4]={};
  for(int i=0;i<n;i++){
    auto l=lines[i];
    if(!l.score) continue;
    const double x=2.*i/(n-1)-1,y=2.*(l.at-lo)/span-1;
    const double v[4]={1,x,-x*y,y};
    for(int r=0;r<3;r++) for(int c=0;c<4;c++) m[r][c]+=v[r]*v[c];
  }
  for(int r=0;r<3;r++){
    if(abs(m[r][r])<1e-6) return;
    double a=m[r][r];
    for(int j=r;j<4;j++) m[r][j]/=a;
    for(int k=0;k<3;k++){
      if(r==k) continue;
      double q=m[k][r];
      for(int j=r;j<4;j++) m[k][j]-=q*m[r][j];
    }
  }
  if(abs(m[2][3])>.32) return;
  double sw=0,sx=0,sy=0,sxx=0,sxy=0;
  for(auto l:lines) if(l.score){
    const double x=(l.at-lo)/span;
    sw++;sx+=x;sy+=l.slope;sxx+=x*x;sxy+=x*l.slope;
  }
  const double den=sw*sxx-sx*sx;
  if(den<1e-6) return;
  const double slope=(sw*sxy-sx*sy)/den,offset=(sy-slope*sx)/sw;
  for(int i=0;i<n;i++){
    double x=2.*i/(n-1)-1,t=((m[0][3]+m[1][3]*x)/(1+m[2][3]*x)+1)*.5;
    auto &l=lines[i];
    float center=lo+span*t,angle=offset+slope*t;
    float blend=l.score?.18f:0;
    l.at=center+blend*(l.at-center);
    l.slope=angle+blend*(l.slope-angle);
  }
}

struct Axis {
  int len,span;
  vector<Line> peaks;
  vector<Line> near;
  Axis(const vector<int>& gray,int w,int h,bool vertical):len(vertical?w:h),span(vertical?h:w),near(len){
    // Vote only with dark ridges with brighter pixels on both sides.
    // Each candidate crosses the image midline at 'at'.
    vector<pair<int,int>> ridges;
    for(int y=1;y<span-1;y++) for(int x=4;x<len-4;x++){
      int i=vertical?y*w+x:x*w+y,k=vertical?1:w;
      if(gray[i]>gray[i-k] || gray[i]>=gray[i+k]) continue;
      if(min(gray[i-3*k],gray[i+3*k])-gray[i]>=16 ||
         min(gray[i-4*k],gray[i+4*k])-gray[i]>=25)
        ridges.emplace_back(x,y-span/2);
    }
    // Stone centers lie on grid lines even when the ink is completely covered.
    // Pair opposite gradient edges, keeping only roughly uniform interiors.
    const int dim=min(len,span);
    for(int y=0;y<span;y++){
      const int start=vertical?y*w:y,k=vertical?1:w;
      int last=-1,polarity=0;
      for(int x=2;x<len-2;x++){
        const int idx=start+x*k;
        int diff=gray[idx+k]-gray[idx-k];
        if(abs(diff)<30 || abs(diff)<abs(gray[idx]-gray[idx-2*k]) ||
           abs(diff)<=abs(gray[idx+2*k]-gray[idx])) continue;
        const int width=x-last;
        if(last>=0 && diff*polarity<0 && width>=dim/45 && width<=dim/8){
          const int center=last+width/2;
          const int level=gray[start+center*k];
          int low=255,high=0;
          for(int j=last+width/5;j<x-width/5;j+=2){
            int v=gray[start+j*k];
            low=min(low,v);high=max(high,v);
          }
          if(high-low<52 && (diff<0?level>125:level<100))
            ridges.emplace_back(center,y-span/2);
        }
        polarity=diff;last=x;
      }
    }
    vector<Line> best(len);
    vector<int> hist(len+2);
    for(int step=-100;step<=100;step++){
      float slope=step*0.005f;
      fill(hist.begin(),hist.end(),0);
      for(auto pt:ridges){
        int idx=int(pt.first-pt.second*slope+0.5f);
        if(idx>=0 && idx<len) hist[idx+1]++;
      }
      for(int x=0;x<len;x++){
        float strength=(hist[x]+2*hist[x+1]+hist[x+2])*0.5f;
        if(strength>best[x].score) best[x]={float(x),slope,strength};
      }
    }
    for(int x=2;x<len-2;x++){
      auto l=best[x];
      if(l.score<min(w,h)*0.045f || l.score<best[x-1].score || l.score<=best[x+1].score ||
         l.score<best[x-2].score || l.score<best[x+2].score) continue;
      peaks.push_back(l);
    }
    sort(peaks.begin(),peaks.end(),[](Line a,Line b){return a.score>b.score;});
    if(peaks.size()>52) peaks.resize(52);
    for(auto l:peaks) for(int k=-5;k<=5;k++){
      int x=int(l.at)+k;
      if(x<0 || x>=len) continue;
      float vote=l.score/(1+0.12f*k*k);
      if(vote>near[x].score) near[x]={l.at,l.slope,vote};
    }
  }

  vector<Family> fit(int n)const{
    vector<Family> result;
    constexpr size_t limit=6;
    if(peaks.size()<size_t(n/2)) return result;
    const float typical=peaks[min(size_t(n/3),peaks.size()-1)].score;
    const int m=min(len,span);
    // A perspective grid has fractional-linear rather than constant spacing.
    for(auto a:peaks) for(auto b:peaks){
      float range=b.at-a.at;
      if(range<m*0.38f || range>m*1.25f || abs(a.slope-b.slope)>0.78f) continue;
      for(int q=-21;q<=34;q++){
        float warp=q*0.02f,total=0;
        int found=0;
        Line lines[19];
        for(int i=0;i<n;i++){
          const float u=float(i)/(n-1),t=u*(1+warp)/(1+u*warp);
          const float pos=a.at+range*t,angle=a.slope+(b.slope-a.slope)*t;
          auto l=near[clamp(int(pos+0.5f),0,len-1)];
          float err=abs(l.slope-angle);
          if(l.score>0 && err<0.04f){
            total+=min(1.25f,l.score/typical)/(1+err*20);
            found++;
            lines[i]=l;
          } else lines[i]={pos,angle,0};
        }
        if(found*3<n*2) continue;
        float quality=(total+found*0.45f)/powf(n,0.60f)*sqrtf(range/m);
        if(result.size()==limit && quality<=result.back().quality) continue;
        size_t j=0;
        float radius=.35f*range/(n-1);
        for(;j<result.size();j++){
          const auto &kept=result[j].lines;
          if(abs(kept.front().at-lines[0].at)<radius &&
             abs(kept.back().at-lines[n-1].at)<radius) break;
        }
        if(j<result.size() && quality<=result[j].quality) continue;
        if(j==result.size()){
          if(j==limit) j--;
          else result.emplace_back();
        }
        result[j].quality=quality;
        result[j].lines.assign(lines,lines+n);
        while(j && result[j].quality>result[j-1].quality){
          swap(result[j],result[j-1]);j--;
        }
      }
    }
    return result;
  }
};

// Suppress the subpixel pattern of photographed displays before sampling.
// A separable [1,2,1] filter keeps narrow grid lines visible.
inline vector<uint8_t> lowPass(Image img){
  vector<uint8_t> rgb(img.w*img.h*4);
  vector<int> rows(3*img.w*3);
  for(int y=0;y<=img.h;y++){
    int *row=&rows[(y%3)*img.w*3];
    for(int x=0;x<img.w;x++){
      auto a=img.pixel(x-1,y),b=img.pixel(x,y),c=img.pixel(x+1,y);
      for(int i=0;i<3;i++) row[3*x+i]=a[i]+2*b[i]+c[i];
    }
    if(!y) continue;
    auto a=&rows[(max(y-2,0)%3)*img.w*3];
    auto b=&rows[((y-1)%3)*img.w*3];
    auto dest=&rgb[4*(y-1)*img.w];
    for(int x=0;x<img.w;x++){
      for(int i=0;i<3;i++){
        int j=3*x+i;
        dest[4*x+i]=(a[j]+2*b[j]+row[j]+8)/16;
      }
    }
  }
  return rgb;
}

inline Point pitch(const vector<Point>& grid,int n,int i,bool row){
  const int step=row?n:1;
  const bool last=(row?i/n:i%n)==n-1;
  auto a=grid[i],b=grid[i+(last?-step:step)];
  return last?Point{a.x-b.x,a.y-b.y}:Point{b.x-a.x,b.y-a.y};
}

// A plausible family of parallel lines alone can come from screen texture,
// text or part of a larger board. Score the proposed intersections in 2D.
// Empty intersections have two dark crossing ridges. Stones have a fairly
// uniform center that contrasts with the wood in the four diagonal gaps.
inline float agreement(const Image& img,const vector<Point>& grid,int n){
  float total=0,edge=0;
  for(int i=0;i<n*n;i++){
    Point p=grid[i],a=pitch(grid,n,i,false),b=pitch(grid,n,i,true);
    auto color=[&](float u,float v){
      return img.pixel(int(p.x+u*a.x+v*b.x+.5f),int(p.y+u*a.y+v*b.y+.5f));
    };
    auto luma=[](const uint8_t* c){return (c[0]+2*c[1]+c[2])*.25f;};
    float light=0,wood=0,chroma=0,base=0;
    float lo=256,hi=0,vx=0,vy=0;
    for(float x:{-1.f,1.f}){
      for(float y:{-1.f,1.f}){
        auto inside=color(x*.19f,y*.19f),outside=color(x*.485f,y*.485f);
        float l=luma(inside);
        light+=l;lo=min(lo,l);hi=max(hi,l);
        wood+=luma(outside);
        chroma+=inside[0]-inside[2];
        base+=outside[0]-outside[2];
      }
      float u=255,v=255;
      for(float t:{-.12f,-.08f,-.04f,0.f,.04f,.08f,.12f}){
        u=min(u,luma(color(t,x*.21f)));
        v=min(v,luma(color(x*.21f,t)));
      }
      vx+=u;vy+=v;
    }
    float level=max(42.f,wood*.25f);
    float ink=clamp((light*.25f-max(vx,vy)*.5f)/level*3.f,0.f,1.f);
    float contrast=max((wood-light)*.25f,(base-chroma)*.45f);
    if(light>wood) contrast=max(contrast,(light-wood)*.12f);
    float disc=clamp((contrast-.18f*(hi-lo))/level*2.f,0.f,1.f);
    float certainty=max(ink,disc)*clamp(1.25f-(hi-lo)/level,.15f,1.f);
    total+=certainty;
    if(i%n==0 || i%n==n-1 || i<n || i>=n*(n-1)) edge+=certainty;
  }
  return .70f*total/(n*n)+.30f*edge/(4*n-4);
}

// A shift by one row can still agree with almost all interior lines.
// Check the strips halfway between stones just outside each outer line.
inline float frameSupport(const Image &img,const vector<Point>& grid,int n){
  vector<float> wood,light;
  wood.reserve(n*n);light.reserve(n*n);
  for(int i=0;i<n*(n-1);i++){
    if(i%n==n-1) continue;
    auto p=grid[i],q=grid[i+n+1];
    auto c=img.pixel(lround(.5f*(p.x+q.x)),lround(.5f*(p.y+q.y)));
    wood.push_back(c[0]-c[2]);
    light.push_back((c[0]+2*c[1]+c[2])*.25f);
  }
  const float base=Classifier::median(light),warm=Classifier::median(wood);
  float weakest=1;
  for(int k=0;k<4;k++){
    bool column=k>=2;
    int off=(k%2)?n-1:0;
    float score=0;
    for(int j=0;j<n-1;j++){
      int i=column?j*n+off:off*n+j;
      auto a=pitch(grid,n,i,column),b=pitch(grid,n,i,!column),p=grid[i];
      float u=off?.32f:-.32f;
      auto c=img.pixel(lround(p.x+.5f*a.x+u*b.x),lround(p.y+.5f*a.y+u*b.y));
      float l=(c[0]+2*c[1]+c[2])*.25f;
      float support=clamp(l/max(25.f,base*.70f),0.f,1.f);
      if(warm>35) support=min(support,clamp((c[0]-c[2]+7)/(.65f*(warm+7)),0.f,1.f));
      else support*=clamp(1.6f-abs(l-base)/max(25.f,base)*1.6f,0.f,1.f);
      score+=support;
    }
    weakest=min(weakest,score/(n-1));
  }
  return min(1.f,.73f+.47f*weakest);
}

// Estimate sub-cell offsets of visible ink, pooling all the crossings on
// a line. This helps thin or faint grid lines that fall between samples.
inline void alignInk(const Image& img,Board& board){
  const int n=board.size;
  const auto &grid=board.grid;
  vector<Point> result=grid;
  for(bool row:{false,true}) for(int j=0;j<n;j++){
    float sw=0,sx=0,sxx=0,sy=0,sxy=0;
    for(int k=0;k<n;k++){
      int i=row?j*n+k:k*n+j;
      auto p=grid[i],a=pitch(grid,n,i,!row),b=pitch(grid,n,i,row);
      float t=2.f*k/(n-1)-1;
      for(float dir:{-1.f,1.f}){
        if((!k && dir<0) || (k==n-1 && dir>0)) continue;
        auto level=[&](float step){
          int sum=0;
          for(float d:{.16f,.24f,.32f}){
            auto c=img.pixel(lround(p.x+dir*d*a.x+step*b.x),
                             lround(p.y+dir*d*a.y+step*b.y));
            sum+=c[0]+2*c[1]+c[2];
          }
          return sum/12.f;
        };
        float best=10,delta=0;
        for(int l=-7;l<=7;l++){
          float s=l*.025f;
          float v=(min(level(s-.10f),level(s+.10f))-level(s))/(1+16*s*s);
          if(v>best){best=v;delta=s;}
        }
        if(best>10){
          float w=min(1.f,best/36);
          sw+=w;sx+=w*t;sxx+=w*t*t;sy+=w*delta;sxy+=w*t*delta;
        }
      }
    }
    float det=sw*sxx-sx*sx;
    if(sw<n*.4f || det<sw) continue;
    float intercept=(sy*sxx-sxy*sx)/det,slope=(sxy*sw-sy*sx)/det;
    for(int k=0;k<n;k++){
      int i=row?j*n+k:k*n+j;
      auto d=pitch(grid,n,i,row);
      float shift=clamp(intercept+slope*(2.f*k/(n-1)-1),-.13f,.13f);
      result[i].x+=d.x*shift;
      result[i].y+=d.y*shift;
    }
  }
  board.grid=std::move(result);
}

inline Board scan(Image img,const float *weights,int requested=0){
  if(img.w<128 || img.h<128 || img.w>2000 || img.h>2000) return {};
  auto filtered=lowPass(img);
  img.rgb=filtered.data();
  const float scale=min(1.f,920.f/max(img.w,img.h));
  const int w=int(img.w*scale),h=int(img.h*scale);
  vector<int> gray(w*h);
  for(int y=0;y<h;y++) for(int x=0;x<w;x++){
    auto c=img.pixel(int(x/scale),int(y/scale));
    gray[y*w+x]=(c[0]+2*c[1]+c[2])/4;
  }
  Axis vx(gray,w,h,true),hy(gray,w,h,false);
  Board out;
  float best=0;
  for(int n:{19,13,9}){
    if(requested && requested!=n) continue;
    auto xs=vx.fit(n),ys=hy.fit(n);
    for(auto &x:xs) regularize(x);
    for(auto &y:ys) regularize(y);
    for(const auto &x:xs) for(const auto &y:ys){
      const float aspect=(x.lines.back().at-x.lines.front().at)/(y.lines.back().at-y.lines.front().at);
      if(aspect<0.62f || aspect>1.6f) continue;
      float support=sqrtf(x.quality*y.quality*min(aspect,1/aspect));
      if(support<=best) continue;
      vector<Point> pts;
      pts.reserve(n*n);
      bool valid=true;
      for(auto row:y.lines) for(auto col:x.lines){
        float a=col.at-col.slope*(h/2),b=row.at-row.slope*(w/2);
        float u=(a+col.slope*b)/(1-row.slope*col.slope),v=b+row.slope*u;
        if(u<0||v<0||u>=w||v>=h) valid=false;
        pts.push_back({u/scale,v/scale});
      }
      if(!valid) continue;
      float match=agreement(img,pts,n);
      float score=support*(.52f+.48f*match)*frameSupport(img,pts,n);
      if(score>best){
        out.grid=std::move(pts);out.size=n;best=score;
      }
    }
  }
  if(!out.size || best<1.4f) return {};
  Classifier classifier;
  classifier.params=weights;
  classifier.calibrate(img,out);
  if(classifier.warmth<classifier.base*.20f){
    alignInk(img,out);
    classifier.calibrate(img,out);
  }
  int n=out.size;
  for(int i=0;i<n*n;i++){
    const Point p=out.grid[i];
    out.cells.push_back(classifier.classify(img,p,pitch(out.grid,n,i,false),pitch(out.grid,n,i,true)));
  }
  if(classifier.confirmations<n*n*.60f) return {};
  return out;
}
}
