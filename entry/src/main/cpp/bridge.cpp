#include "search/search.h"
#include "neuralnet/nninterface.h"
#include "core/config_parser.h"
#include <condition_variable>
#include <thread>
using namespace std;
using Json = nlohmann::json;

class Engine {
  Logger logger;
  unique_ptr<NNEvaluator> net;
  string loadedPath;
  mutex lock;
  condition_variable wake;
  atomic<unsigned> version{0};
  string pending, result;
  bool quitting = false;
  thread worker;

  void publish(unsigned id, const Json& obj) {
    string data = obj.dump();
    lock_guard<mutex> guard(lock);
    if(id == version) result.swap(data);
  }
  void analyze(unsigned id, const Json& q) {
    if(!net || loadedPath!=q.at("path").get<string>()) {
      net.reset();
      ConfigParser cfg;
      net.reset(new NNEvaluator("HMGO",q.at("path").get<string>(),"",&logger,1,19,19,false,true,
        12,10,false,"",enabled_t::False,1,vector<int>{0},"hmgo-nn",true,0,cfg));
      net->spawnServerThreads();
      loadedPath=q.at("path").get<string>();
    }
    if(id != version) return;
    int n=q.at("size"), limit=q.at("limit");
    int h=q.value("height",n);
    if(n<2 || n>19 || h<2 || h>19||limit<2||limit>50000) throw StringError("Invalid board or visits");
    Board b(n,h);
    auto loc=[n,h](int p) {
      if(p < -1 || p>=n*h) throw StringError("Invalid point");
      return p==-1 ? Board::PASS_LOC : Location::getLoc(p%n,p/n,n);
    };
    auto color=[](int c){return c==1 ? P_BLACK : P_WHITE;};
    for(auto& s:q.at("setup")) {
      Loc l=loc(s.at("p"));
      if(l==Board::PASS_LOC || !b.setStone(l,color(s.at("c")))) throw StringError("Invalid setup");
    }
    const auto& moves=q.at("moves");
    Player pla=color(q.at("turn"));
    Rules rules=Rules::parseRulesWithoutKomi("chinese",q.at("komi"));
    BoardHistory hist(b,moves.empty()?pla:color(moves[0].at("c")),rules,0,BoardHistoryModes());
    for(auto& m:moves) {
      Loc l=loc(m.at("p"));
      Player c=color(m.at("c"));
      if(!hist.isLegal(b,l,c)) throw StringError("Illegal move in record");
      hist.makeBoardMoveAssumeLegal(b,l,c,nullptr);
    }
    SearchParams params=SearchParams::basicDecentParams();
    params.numThreads=1;
    params.nodeTableShardsPowerOfTwo=10;
    params.maxVisits=limit;
    params.maxTime=0.42;
    Search search(params,net.get(),&logger,"hmgo-search");
    search.setAlwaysIncludeOwnerMap(true);
    search.setPosition(pla,b,hist);
    function<bool()> cancel=[&]{return id!=version;};
    while(!cancel()) {
      int64_t before=search.getRootVisits();
      search.runWholeSearch(pla,&cancel);
      if(cancel()) return;
      Json out;
      if(!search.getAnalysisJson(P_BLACK,16,true,false,true,false,false,false,false,false,out))
        throw StringError("No analysis available");
      auto& choices=out["moveInfos"];
      if(choices.size()>8) choices.erase(choices.begin()+8,choices.end());
      bool done=search.getRootVisits()>=limit || search.getRootVisits()<=before;
      out["done"]=done;
      publish(id,out);
      if(done) break;
    }
  }
  void loop() {
    Board::initHash();
    ScoreValue::initTables();
    NeuralNet::globalInitialize();
    unsigned last=0;
    for(;;) {
      unique_lock<mutex> guard(lock);
      wake.wait(guard,[&]{return last!=version || quitting;});
      if(quitting) return;
      last=version;
      string data=pending;
      guard.unlock();
      if(data.empty()) continue;
      try { analyze(last,Json::parse(data)); }
      catch(const exception& e) { publish(last,Json{{"error",e.what()}}); }
    }
  }
public:
  Engine():worker(&Engine::loop,this) {}
  ~Engine() {
    { lock_guard<mutex> guard(lock); quitting=true; ++version; }
    wake.notify_one();
    worker.join();
    net.reset();
    NeuralNet::globalCleanup();
  }
  void submit(string data) {
    lock_guard<mutex> guard(lock);
    pending=std::move(data);
    result.clear();
    ++version;
    wake.notify_one();
  }
  string read() {
    lock_guard<mutex> guard(lock);
    string data;
    data.swap(result);
    return data;
  }
};
#ifdef HOST_TEST
#include <iostream>
int main() {
  Engine engine;
  string line;
  while(getline(cin,line)) {
    engine.submit(line);
    for(;;) {
      this_thread::sleep_for(chrono::milliseconds(50));
      string s=engine.read();
      if(s.empty()) continue;
      cout<<s<<endl;
      Json r=Json::parse(s);
      if(r.contains("error")) return 1;
      if(r.at("done").get<bool>()) break;
    }
  }
}
#else
#include <napi/native_api.h>
#include "scanner.hpp"
static Engine& getEngine(){ static Engine instance; return instance; }
static napi_value submit(napi_env env,napi_callback_info info) {
  napi_value arg, ret;
  size_t count=1, len=0;
  napi_get_cb_info(env,info,&count,&arg,nullptr,nullptr);
  if(count && napi_get_value_string_utf8(env,arg,nullptr,0,&len)==napi_ok) {
    string s(len,'\0');
    napi_get_value_string_utf8(env,arg,s.data(),len+1,&len);
    getEngine().submit(std::move(s));
  }
  napi_get_undefined(env,&ret);
  return ret;
}
static napi_value poll(napi_env env,napi_callback_info) {
  string data=getEngine().read();
  napi_value ret;
  napi_create_string_utf8(env,data.c_str(),data.size(),&ret);
  return ret;
}
static napi_value init(napi_env env,napi_value exports) {
  napi_property_descriptor props[]={
    {"scan",nullptr,scanPhoto,nullptr,nullptr,nullptr,napi_default,nullptr},
    {"submit",nullptr,submit,nullptr,nullptr,nullptr,napi_default,nullptr},
    {"poll",nullptr,poll,nullptr,nullptr,nullptr,napi_default,nullptr}};
  napi_define_properties(env,exports,std::size(props),props);
  return exports;
}
static napi_module module={1,0,nullptr,init,"entry",nullptr,{0}};
extern "C" __attribute__((constructor)) void RegisterHMGO(){napi_module_register(&module);}
#endif

