#include "onnxruntime_cxx_api.h"
#include <vector>
#include <array>
#include <cmath>
#include <random>
#include <complex>
#include <algorithm>
#include <memory>
#include <stdint.h>
using Vec=std::vector<float>;
using namespace std;
static Ort::Env &environment(){static Ort::Env env(ORT_LOGGING_LEVEL_ERROR,"NEVA");return env;}
static unique_ptr<Ort::Session> loadNet(const char* root,const char* file){
 Ort::SessionOptions opt; opt.SetIntraOpNumThreads(2);opt.SetInterOpNumThreads(1);
 opt.DisableCpuMemArena();opt.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_BASIC);
 return make_unique<Ort::Session>(environment(),(string(root)+"/"+file).c_str(),opt);
}
template<class T> Ort::Value tensor(T* x,size_t len,initializer_list<int64_t> shape){
 auto mem=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
 return Ort::Value::CreateTensor<T>(mem,x,len,shape.begin(),shape.size());
}
static unique_ptr<Ort::Session> bert;
extern "C" int loadBrain(char* path){
 try{bert=loadNet(path,"model.onnx");return 1;}catch(...){return 0;}
}
extern "C" int embedPhrase(int64_t* ids,int count,float* result){
 try{
 if(!bert)return 0;
 vector<int64_t> masks(count,1);
 Ort::Value xs[]={tensor(ids,count,{1,count}),tensor(masks.data(),count,{1,count})};
 const char* names[]={"input_ids","attention_mask"};const char* output="sentence_embedding";
 auto y=bert->Run(Ort::RunOptions{nullptr},names,xs,2,&output,1);
 if(y[0].GetTensorTypeAndShapeInfo().GetElementCount()!=312)return 0;
 copy_n(y[0].GetTensorData<float>(),312,result);return 1;
 }catch(...){return 0;}
}
// OpenVoice V2 uses a 1024 point periodic Hann window and 384 samples of reflection padding.
static Vec features(int16_t* src,int n,int rate){
 int len=int(ceil(n*22050.0/rate)); Vec a(len);
 for(int i=0;i<len;i++){double f=i*rate/22050.;int j=min(int(f),n-1);
 a[i]=((1-(f-j))*src[j]+(f-j)*src[min(j+1,n-1)])/32768.;}
 Vec spec;spec.reserve(len/256*513);
 for(int i=0;i<len/256;i++){
 complex<float> x[1024];
 for(int j=0;j<1024;j++){
 int k=abs(i*256+j-384);if(k>=len)k=2*len-k-2;
 x[j]=a[k]*float(.5-.5*cos(2*M_PI*j/1024));}
 for(int u=1,v=0;u<1024;u++){int bit=512;for(;v&bit;bit>>=1)v^=bit;v^=bit;if(u<v)swap(x[u],x[v]);}
 for(int step=1;step<1024;step*=2){
 complex<float> w=polar(1.f,float(-M_PI/step));
 for(int j=0;j<1024;j+=step*2){complex<float> mult=1;
 for(int k=j;k<j+step;k++){auto b=x[k+step]*mult;x[k+step]=x[k]-b;x[k]+=b;mult*=w;}}}
 for(int j=0;j<=512;j++)spec.push_back(sqrtf(norm(x[j])+1e-6f));
 }return spec;
}
struct Voice{
 unique_ptr<Ort::Session> encoder,converter; Vec target;
 Vec speaker(Vec& f){
 auto x=tensor(f.data(),f.size(),{1,int64_t(f.size()/513),513});
 const char* name="spec";auto out=encoder->GetOutputNameAllocated(0,Ort::AllocatorWithDefaultOptions{});const char* dst=out.get();
 auto y=encoder->Run(Ort::RunOptions{nullptr},&name,&x,1,&dst,1);
 if(y[0].GetTensorTypeAndShapeInfo().GetElementCount()!=256)throw 1;
 auto p=y[0].GetTensorData<float>();return Vec(p,p+256);
 }
};
extern "C" void* newVoice(char* path,int16_t* raw,int n){
 try{auto v=make_unique<Voice>();
 v->encoder=loadNet(path,"ref_encoder.onnx");v->converter=loadNet(path,"converter.onnx");
 auto f=features(raw,n,22050);v->target=v->speaker(f);return v.release();}catch(...){return nullptr;}
}
extern "C" void freeVoice(void* ptr){delete static_cast<Voice*>(ptr);}
extern "C" int applyVoice(void* ptr,int16_t* raw,int n,int16_t* out,int cap){
 try{auto v=static_cast<Voice*>(ptr);
 auto f=features(raw,n,8000);auto src=v->speaker(f);
 int64_t t=f.size()/513;Vec spec(f.size()),noise(t*192);
 for(int i=0;i<t;i++)for(int j=0;j<513;j++)spec[j*t+i]=f[i*513+j];
 mt19937 gen(1);normal_distribution<float> d;
 for(auto& val:noise)val=d(gen);
 Ort::Value xs[]={tensor(spec.data(),spec.size(),{1,513,t}),tensor(noise.data(),noise.size(),{1,192,t}),tensor(src.data(),256,{1,256,1}),tensor(v->target.data(),256,{1,256,1})};
 const char* names[]={"spec","noise","src_se","tgt_se"};
 auto label=v->converter->GetOutputNameAllocated(0,Ort::AllocatorWithDefaultOptions{});const char* name=label.get();
 auto y=v->converter->Run(Ort::RunOptions{nullptr},names,xs,4,&name,1);
 size_t count=y[0].GetTensorTypeAndShapeInfo().GetElementCount();
 if(count>size_t(cap))return 0;
 const float* p=y[0].GetTensorData<float>();float peak=0;
 for(size_t i=0;i<count;i++){if(!isfinite(p[i]))return 0;peak=max(peak,abs(p[i]));}
 if(peak<.003)return 0;
 for(size_t i=0;i<count;i++)out[i]=int16_t(26000*p[i]/peak);return int(count);
 }catch(...){return 0;}
}
