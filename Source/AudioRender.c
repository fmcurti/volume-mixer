#include "AudioRender.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
struct MixerRender { _Atomic float target; _Atomic float peak; float current; };
MixerRender *MixerRenderCreate(float gain) {
    MixerRender *s = calloc(1, sizeof(*s));
    if (s) { atomic_init(&s->target, gain); atomic_init(&s->peak, 0); s->current = gain; }
    return s;
}
void MixerRenderDestroy(MixerRender *s) { free(s); }
void MixerRenderSetGain(MixerRender *s, float gain) { atomic_store_explicit(&s->target, fmaxf(0, fminf(1, gain)), memory_order_relaxed); }
float MixerRenderPeak(MixerRender *s) { return atomic_exchange_explicit(&s->peak, 0, memory_order_relaxed); }
static float sample(const AudioBufferList *list, unsigned channel, unsigned frame) {
    for (unsigned i=0; i<list->mNumberBuffers; i++) {
        const AudioBuffer *b = &list->mBuffers[i];
        if (channel < b->mNumberChannels) {
            unsigned index = frame * b->mNumberChannels + channel;
            return b->mData && index < b->mDataByteSize / sizeof(float) ? ((float *)b->mData)[index] : 0;
        }
        channel -= b->mNumberChannels;
    }
    return 0;
}
OSStatus MixerRenderCallback(AudioObjectID device, const AudioTimeStamp *now,
    const AudioBufferList *input, const AudioTimeStamp *inputTime,
    AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    MixerRender *s = context;
    unsigned channels=0, frames=0;
    for (unsigned i=0; i<input->mNumberBuffers; i++) channels += input->mBuffers[i].mNumberChannels;
    for (unsigned i=0; i<output->mNumberBuffers; i++) {
        AudioBuffer *b = &output->mBuffers[i];
        if (b->mData) memset(b->mData, 0, b->mDataByteSize);
        if (b->mNumberChannels) { unsigned n = b->mDataByteSize / (sizeof(float)*b->mNumberChannels); if(n>frames) frames=n; }
    }
    if (channels < 2) return noErr;
    // The private aggregate stacks the stereo process tap after hardware input streams.
    unsigned offset=channels-2;
    float target=atomic_load_explicit(&s->target, memory_order_relaxed), peak=0;
    for (unsigned f=0; f<frames; f++) {
        float delta=target-s->current;
        s->current += fmaxf(-0.002f, fminf(0.002f,delta));
        unsigned ch=0;
        for (unsigned i=0; i<output->mNumberBuffers; i++) {
            AudioBuffer *b=&output->mBuffers[i];
            for (unsigned c=0; c<b->mNumberChannels; c++, ch++) {
                unsigned index=f*b->mNumberChannels+c;
                if(ch>=2 || !b->mData || index>=b->mDataByteSize/sizeof(float)) continue;
                float v=sample(input,offset+ch,f)*s->current;
                ((float *)b->mData)[index]=v;
                peak=fmaxf(peak,fabsf(v));
            }
        }
    }
    atomic_store_explicit(&s->peak, peak, memory_order_relaxed);
    return noErr;
}
OSStatus MixerUseTapOnly(AudioObjectID device, AudioDeviceIOProcID proc) {
    AudioObjectPropertyAddress a = { kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain };
    UInt32 bytes=0;
    OSStatus status=AudioObjectGetPropertyDataSize(device,&a,0,NULL,&bytes);
    if(status) return status;
    UInt32 count=bytes/sizeof(AudioObjectID);
    if(!count) return kAudioHardwareBadDeviceError;
    UInt32 size=(UInt32)(sizeof(AudioHardwareIOProcStreamUsage)+(count-1)*sizeof(UInt32));
    AudioHardwareIOProcStreamUsage *usage=calloc(1,size);
    if(!usage) return kAudioHardwareUnspecifiedError;
    usage->mIOProc=(void *)proc;
    usage->mNumberStreams=count;
    usage->mStreamIsOn[count-1]=1;
    a.mSelector=kAudioDevicePropertyIOProcStreamUsage;
    status=AudioObjectSetPropertyData(device,&a,0,NULL,size,usage);
    free(usage);
    return status;
}
OSStatus MixerInstallRender(AudioObjectID device, MixerRender *state, AudioDeviceIOProcID *proc) {
    return AudioDeviceCreateIOProcID(device, MixerRenderCallback, state, proc);
}
