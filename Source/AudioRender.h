#include <CoreAudio/CoreAudio.h>
typedef struct MixerRender MixerRender;
MixerRender *MixerRenderCreate(float gain);
void MixerRenderDestroy(MixerRender *state);
void MixerRenderSetGain(MixerRender *state, float gain);
float MixerRenderPeak(MixerRender *state);
OSStatus MixerRenderCallback(AudioObjectID device, const AudioTimeStamp *now,
    const AudioBufferList *input, const AudioTimeStamp *inputTime,
    AudioBufferList *output, const AudioTimeStamp *outputTime, void *context);
OSStatus MixerUseTapOnly(AudioObjectID device, AudioDeviceIOProcID proc);
OSStatus MixerInstallRender(AudioObjectID device, MixerRender *state, AudioDeviceIOProcID *proc);
