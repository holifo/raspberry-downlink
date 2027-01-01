/* A stand-in for SDRplay's header with the parts sdrplay_rx.c uses, for test_sdrplay.py: the real one comes
 * with SDRplay's API (sdrplay.com) and is not ours to ship. */
#pragma once
#define SDRPLAY_MAX_DEVICES 16
#define SDRPLAY_RSP1_ID 1
#define SDRPLAY_RSP1A_ID 255
#define SDRPLAY_RSP2_ID 2
#define SDRPLAY_RSPduo_ID 3
#define SDRPLAY_RSPdx_ID 4
#define SDRPLAY_RSP1B_ID 6
#define SDRPLAY_RSPdxR2_ID 7
#define E(n) sdrplay_api_##n
typedef void *HANDLE;
typedef enum { E(Success), E(Fail) } E(ErrT);
typedef enum { E(Update_Tuner_Gr) = 0x8000, E(Update_Ctrl_OverloadMsgAck) = 0x4000000 } E(ReasonForUpdateT);
typedef enum { E(Update_Ext1_None) } E(ReasonForUpdateExtension1T);
typedef enum { E(DbgLvl_Disable) } E(DbgLvl_t);
typedef enum { E(Tuner_A) = 1, E(Tuner_B) = 2 } E(TunerSelectT);
typedef enum { E(RspDuoMode_Single_Tuner) = 1 } E(RspDuoModeT);
typedef enum { E(BW_1_536) = 1536, E(BW_5_000) = 5000 } E(Bw_MHzT);
typedef enum { E(IF_Zero) } E(If_kHzT);
typedef enum { E(AGC_DISABLE), E(AGC_50HZ) = 2 } E(AgcControlT);
typedef enum { E(Overload_Detected), E(Overload_Corrected) } E(PowerOverloadCbEventIdT);
typedef enum { E(GainChange), E(PowerOverloadChange), E(DeviceRemoved), E(RspDuoModeChange), E(DeviceFailure) } E(EventT);
typedef enum { E(RspDx_ANTENNA_A), E(RspDx_ANTENNA_B), E(RspDx_ANTENNA_C) } E(RspDx_AntennaSelectT);
typedef enum { E(Rsp2_ANTENNA_A) = 5, E(Rsp2_ANTENNA_B) = 6 } E(Rsp2_AntennaSelectT);
typedef enum { E(Rsp2_AMPORT_2), E(Rsp2_AMPORT_1) } E(Rsp2_AmPortSelectT);
typedef enum { E(RspDuo_AMPORT_2), E(RspDuo_AMPORT_1) } E(RspDuo_AmPortSelectT);
typedef struct { char SerNo[64]; unsigned char hwVer; E(TunerSelectT) tuner; E(RspDuoModeT) rspDuoMode; HANDLE dev; } E(DeviceT);
typedef struct { int gRdB; unsigned char LNAstate; } E(GainT);
typedef struct {
  E(Bw_MHzT) bwType; E(If_kHzT) ifType; E(GainT) gain;
  struct { double rfHz; } rfFreq;
  struct { unsigned char dcCal, speedUp; int trackTime; } dcOffsetTuner;
} E(TunerParamsT);
typedef struct {
  struct { unsigned char DCenable, IQenable; } dcOffset;
  struct { E(AgcControlT) enable; int setPoint_dBfs; } agc;
} E(ControlParamsT);
typedef struct {
  struct { double fsHz; } fsFreq;
  struct { unsigned char biasTEnable; E(RspDx_AntennaSelectT) antennaSel; } rspDxParams;
} E(DevParamsT);
typedef struct {
  E(TunerParamsT) tunerParams; E(ControlParamsT) ctrlParams;
  struct { unsigned char biasTEnable; } rsp1aTunerParams;
  struct { unsigned char biasTEnable; E(Rsp2_AmPortSelectT) amPortSel; E(Rsp2_AntennaSelectT) antennaSel; } rsp2TunerParams;
  struct { unsigned char biasTEnable; E(RspDuo_AmPortSelectT) tuner1AmPortSel; } rspDuoTunerParams;
} E(RxChannelParamsT);
typedef struct { E(DevParamsT) *devParams; E(RxChannelParamsT) *rxChannelA, *rxChannelB; } E(DeviceParamsT);
typedef struct { unsigned int firstSampleNum; } E(StreamCbParamsT);
typedef union { struct { E(PowerOverloadCbEventIdT) powerOverloadChangeType; } powerOverloadParams; } E(EventParamsT);
typedef struct {
  void (*StreamACbFn)(short *, short *, E(StreamCbParamsT) *, unsigned int, unsigned int, void *);
  void (*StreamBCbFn)(short *, short *, E(StreamCbParamsT) *, unsigned int, unsigned int, void *);
  void (*EventCbFn)(E(EventT), E(TunerSelectT), E(EventParamsT) *, void *);
} E(CallbackFnsT);
E(ErrT) E(Open)(void);
E(ErrT) E(Close)(void);
E(ErrT) E(LockDeviceApi)(void);
E(ErrT) E(UnlockDeviceApi)(void);
E(ErrT) E(GetDevices)(E(DeviceT) *, unsigned int *, unsigned int);
E(ErrT) E(SelectDevice)(E(DeviceT) *);
E(ErrT) E(ReleaseDevice)(E(DeviceT) *);
const char *E(GetErrorString)(E(ErrT));
E(ErrT) E(DebugEnable)(HANDLE, E(DbgLvl_t));
E(ErrT) E(GetDeviceParams)(HANDLE, E(DeviceParamsT) **);
E(ErrT) E(Init)(HANDLE, E(CallbackFnsT) *, void *);
E(ErrT) E(Uninit)(HANDLE);
E(ErrT) E(Update)(HANDLE, E(TunerSelectT), E(ReasonForUpdateT), E(ReasonForUpdateExtension1T));
