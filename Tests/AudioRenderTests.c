#include "AudioRender.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
static int closeEnough(float a,float b) { return fabsf(a-b)<0.00001f; }
int main(void) {
    float input[]={1,-1,0.5f,-0.5f};
    float output[]={9,9,9,9};
    AudioBufferList in={1,{{2,sizeof(input),input}}};
    AudioBufferList out={1,{{2,sizeof(output),output}}};
    MixerRender *state=MixerRenderCreate(0.5f);
    MixerRenderCallback(0,NULL,&in,NULL,&out,NULL,state);
    assert(closeEnough(output[0],0.5f) && closeEnough(output[1],-0.5f));
    assert(closeEnough(output[2],0.25f) && closeEnough(output[3],-0.25f));
    assert(closeEnough(MixerRenderPeak(state),0.5f));
    // Gain changes ramp smoothly to silence.
    MixerRenderSetGain(state,0);
    for(int i=0;i<300;i++) MixerRenderCallback(0,NULL,&in,NULL,&out,NULL,state);
    assert(output[0]==0 && output[1]==0);
    MixerRenderDestroy(state);
    // Ignore physical inputs before the stereo tap; support planar buffers.
    struct { UInt32 count; AudioBuffer buffers[3]; } planar;
    float mic[]={100,100},left[]={0.8f,0.4f},right[]={-0.8f,-0.4f};
    planar.count=3;
    planar.buffers[0]=(AudioBuffer){1,sizeof(mic),mic};
    planar.buffers[1]=(AudioBuffer){1,sizeof(left),left};
    planar.buffers[2]=(AudioBuffer){1,sizeof(right),right};
    state=MixerRenderCreate(1);
    MixerRenderCallback(0,NULL,(AudioBufferList *)&planar,NULL,&out,NULL,state);
    assert(closeEnough(output[0],0.8f) && closeEnough(output[1],-0.8f));
    assert(closeEnough(output[2],0.4f) && closeEnough(output[3],-0.4f));
    // Null/short source buffers produce silence without accessing outside bounds.
    planar.buffers[1].mData=NULL;
    planar.buffers[2].mDataByteSize=sizeof(float);
    MixerRenderCallback(0,NULL,(AudioBufferList *)&planar,NULL,&out,NULL,state);
    assert(output[0]==0 && output[2]==0 && output[3]==0);
    MixerRenderDestroy(state);
    puts("PASS: gain, stereo, mute ramp, physical-input exclusion, planar audio, null and short buffers");
}
