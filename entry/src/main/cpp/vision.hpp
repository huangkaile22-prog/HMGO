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
  int classify(const Image& img,Point p,Point dx,Point dy)const{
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
    return int(max_element(logits,logits+3)-logits);
  }
};

struct Line { float at=0,slope=0,score=0; };
struct Family { vector<Line> lines; float quality=0; };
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

  Family fit(int n)const{
    Family result;
    if(peaks.size()<size_t(n/2)) return result;
    const float typical=peaks[min(size_t(n/3),peaks.size()-1)].score;
    const int m=min(len,span);
    // A perspective grid has fractional-linear rather than constant spacing.
    for(auto a:peaks) for(auto b:peaks){
      float range=b.at-a.at;
      if(range<m*0.38f || range>m*1.25f || abs(a.slope-b.slope)>0.42f) continue;
      for(int q=-14;q<=14;q++){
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
        if(quality>result.quality){
          result.quality=quality;
          result.lines.assign(lines,lines+n);
        }
      }
    }
    return result;
  }
};

inline Board scan(Image img,const float *weights,int requested=0){
  if(img.w<128 || img.h<128 || img.w>2000 || img.h>2000) return {};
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
    auto x=vx.fit(n),y=hy.fit(n);
    if(!x.quality || !y.quality) continue;
    const float aspect=(x.lines.back().at-x.lines.front().at)/(y.lines.back().at-y.lines.front().at);
    if(aspect<0.62f || aspect>1.6f) continue;
    float score=x.quality*y.quality*min(aspect,1/aspect);
    if(score<=best) continue;
    vector<Point> pts;
    bool valid=true;
    for(auto row:y.lines) for(auto col:x.lines){
      float a=col.at-col.slope*(h/2),b=row.at-row.slope*(w/2);
      float u=(a+col.slope*b)/(1-row.slope*col.slope),v=b+row.slope*u;
      if(u<0||v<0||u>=w||v>=h) valid=false;
      pts.push_back({u/scale,v/scale});
    }
    if(valid){out.grid=std::move(pts);out.size=n;best=score;}
  }
  if(!out.size) return out;
  Classifier classifier;
  classifier.params=weights;
  classifier.calibrate(img,out);
  int n=out.size;
  for(int i=0;i<n*n;i++){
    const Point p=out.grid[i];
    auto delta=[&](int step,bool last){
      Point q=out.grid[i+(last?-step:step)];
      return last?Point{p.x-q.x,p.y-q.y}:Point{q.x-p.x,q.y-p.y};
    };
    out.cells.push_back(classifier.classify(img,p,delta(1,i%n==n-1),delta(n,i/n==n-1)));
  }
  return out;
}
}
