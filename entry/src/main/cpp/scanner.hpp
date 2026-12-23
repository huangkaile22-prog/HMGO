#pragma once
#include "vision.hpp"

namespace {
struct ScanJob {
  napi_async_work work=nullptr;
  napi_deferred deferred=nullptr;
  vector<uint8_t> pixels;
  vector<float> weights;
  int32_t w=0,h=0,n=0;
  string result;
  static void execute(napi_env, void *data){
    auto &job=*static_cast<ScanJob*>(data);
    try {
      auto board=hmvision::scan({job.w,job.h,job.pixels.data()},job.weights.data(),job.n);
      Json coords=Json::array();
      for(auto pt:board.grid) coords.push_back({{"x",pt.x},{"y",pt.y}});
      job.result=Json{{"size",board.size},{"grid",coords},{"cells",board.cells}}.dump();
    } catch(...) {job.result.clear();}
  }
  static void complete(napi_env env,napi_status status,void *data){
    unique_ptr<ScanJob> job(static_cast<ScanJob*>(data));
    napi_value result;
    napi_create_string_utf8(env,job->result.c_str(),job->result.size(),&result);
    if(status==napi_ok && !job->result.empty()) napi_resolve_deferred(env,job->deferred,result);
    else napi_reject_deferred(env,job->deferred,result);
    napi_delete_async_work(env,job->work);
  }
};
napi_value scanPhoto(napi_env env,napi_callback_info info){
  napi_value args[5],task,promise;
  size_t count=5;
  napi_get_cb_info(env,info,&count,args,nullptr,nullptr);
  auto job=make_unique<ScanJob>();
  void *pixels=nullptr,*weights=nullptr;
  size_t bytes=0,len=0;
  if(count!=5||napi_get_value_int32(env,args[1],&job->w)!=napi_ok||
     napi_get_value_int32(env,args[2],&job->h)!=napi_ok||
     napi_get_value_int32(env,args[3],&job->n)!=napi_ok||
     job->w<=0||job->h<=0||job->w>2000||job->h>2000||
     napi_get_arraybuffer_info(env,args[0],&pixels,&bytes)!=napi_ok||
     bytes!=size_t(job->w*job->h*4)||!pixels||
     napi_get_arraybuffer_info(env,args[4],&weights,&len)!=napi_ok||len!=sizeof(float)*hmvision::weightCount||!weights){
    napi_throw_error(env,nullptr,"Invalid photo or classifier data");
    return nullptr;
  }
  job->pixels.resize(bytes);
  memcpy(job->pixels.data(),pixels,bytes);
  job->weights.resize(len/sizeof(float));
  memcpy(job->weights.data(),weights,len);
  napi_create_promise(env,&job->deferred,&promise);
  napi_create_string_utf8(env,"hmgo.recognize",NAPI_AUTO_LENGTH,&task);
  if(napi_create_async_work(env,nullptr,task,ScanJob::execute,ScanJob::complete,job.get(),&job->work)!=napi_ok ||
     napi_queue_async_work(env,job->work)!=napi_ok){
    if(job->work) napi_delete_async_work(env,job->work);
    napi_reject_deferred(env,job->deferred,task);
  }else job.release();
  return promise;
}
}
