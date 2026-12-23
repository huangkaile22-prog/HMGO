#include "vision.hpp"
#include <fstream>
#include <iostream>
using namespace std;
int main(int argc,char **argv){
  vector<float> weights(hmvision::weightCount);
  ifstream model("entry/src/main/resources/rawfile/hmstone.bin",ios::binary);
  if(!model.read((char*)weights.data(),weights.size()*4))return 1;
  for(int i=1;i<argc;i++){
    ifstream file(argv[i],ios::binary);
    int w,h;
    if(!file.read((char*)&w,4)||!file.read((char*)&h,4)||w<1||h<1||w>2000||h>2000)return 2;
    vector<uint8_t> rgb(w*h*4);
    if(!file.read((char*)rgb.data(),rgb.size()))return 3;
    auto b=hmvision::scan({w,h,rgb.data()},weights.data());
    cout<<b.size<<" ";
    for(auto c:b.cells)cout<<c;
    cout<<" ";
    for(auto p:b.grid)cout<<int(p.x)<<","<<int(p.y)<<" ";
    cout<<endl;
  }
}
