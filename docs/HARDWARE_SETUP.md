# Hardware set-up (two nodes)

This is the set-up used for every hardware run in the thesis (Appendix C of the thesis gives the
same information). Values in `<ANGLE_BRACKETS>` are machine-specific and were not recorded.

## 1. Equipment

| | Node A (initiator) | Node B (responder) |
|---|---|---|
| Computer | Windows, MATLAB (version not recorded) | Kali Linux, MATLAB R2026a Update 4 |
| Radio | Ettus USRP N210 | Ettus USRP N210 |
| Daughterboard | UBX | UBX |
| Antenna | 915 MHz band antenna on the **TX/RX** port (model not recorded) | same |
| Host link | one Gigabit Ethernet interface, used only for the radio | same |

Not used in any reported run: attenuators, a cable between the radios, external RF noise sources,
instruments. The antenna separation and positions were not recorded.

```
 [Windows PC, MATLAB] ==GbE== [USRP N210 + UBX]~~ 915 MHz ~~[USRP N210 + UBX] ==GbE== [Kali PC, MATLAB]
       node A                     TX/RX port         air          TX/RX port               node B
                 (no Ethernet or other connection between the two computers)
```

See also `figures/D1_two_node_architecture.png`.

## 2. Connections

1. Connect the antenna to the **TX/RX** SMA port of the UBX daughterboard.
2. Connect the N210 Ethernet port directly to a dedicated Gigabit Ethernet interface of its own
   computer. Do not connect the two computers to each other.
3. Give that interface (`<ETH_IF_A>` / `<ETH_IF_B>`) a static IPv4 address `<HOST_IP_A>` /
   `<HOST_IP_B>` in the subnet of the radio address **192.168.10.2** (the address set in
   `ddca2_config.m`; both radios use it, each behind a different computer). The host addresses and
   interface names used in the thesis were not recorded.

## 3. Checks before transmitting

| # | Check | Command | Transmits? |
|---|---|---|---|
| 1 | Radio visible | `findsdru` (MATLAB) — must list 192.168.10.2 as an N200/N210 platform | no |
| 2 | Support package installed | `matlab.addons.installedAddons` — "Communications Toolbox Support Package for USRP Radio" | no |
| 3 | Antenna-port property | `two_node_hardware/tests/check_sdru_properties` — prints default `ReceiveAntennaPort` (RX2) and confirms TX/RX is accepted; creates objects without contacting a radio | no |
| 4 | Settings | `cfg = ddca2_config("A")` — compare with the table below | no |
| 5 | Software path | `ddca2_simulateTwoNodes(5, 0.3)` and `addpath('tests'); ddca2_runSoftwareTests(5)` | no |
| 6 | Receive path hears anything | `diag_rx_ambient` | no |
| 7 | Tone link test | receiver: `diag_rx_capture(45)`, then other node: `diag_tx_tone(30)` | **yes** |

## 4. Radio settings (`two_node_hardware/ddca2_config.m`)

| Parameter | Value | Field |
|---|---|---|
| Platform | `'N200/N210/USRP2'` | radio objects |
| IP address | 192.168.10.2 | `radioIPAddress` |
| Center frequency | 915 MHz | `centerFrequency` |
| Master clock | 100 MHz | `masterClockRate` |
| Baseband rate | 200 kS/s | `basebandSampleRate` |
| Interp./decim. factor | 500 | `interpolationFactor`, `decimationFactor` |
| Samples per symbol | 40 (→ 5,000 bit/s, DBPSK) | `samplesPerSymbol` |
| TX / RX gain | 5 dB / 12 dB (do not raise TX gain without authorization) | `txGain`, `rxGain` |
| Receive antenna port | TX/RX | `receiveAntennaPort` |
| Transport | int16; receive frames of 200,000 samples (1 s) | radio objects |
| Capture overlap | 80,000 samples (0.4 s) | `captureOverlapSamples` |
| CFO correction | auto, ≤ 10 kHz, tone ≥ 18 dB | `cfoCorrection`, `cfoMaxAbsHz`, `cfoMinStrengthDb` |
| Copies A / B reply / FIN | 3 / 5 / 6, 0.5 s apart | `dataCopies`, `replyCopies`, `finCopies`, `copyDelay` |
| Settle / switch-over / drain | 0.5 / 1.5 / 0.6 s | `radioSettleSeconds`, `radioSwitchDelay`, `txDrainSeconds` |
| Reply timeout, max attempts (A) | 25 s, 6 | `replyTimeout`, `maxAttempts` |
| Idle timeout (B) | 240 s | `responderIdleTimeout` |

## 5. Known hardware issues

- **Receive port.** `comm.SDRuReceiver` defaults to **RX2** on the N210. With the antenna on TX/RX, a
  receiver that does not set `'ReceiveAntennaPort','TX/RX'` hears nothing; both directions then fail
  identically. All receivers here set it. The transmitter object has no port property; the UBX
  transmits on TX/RX.
- **Decimation limit.** With the 100 MHz master clock, a factor of 1000 (100 kS/s) was rejected
  ("invalid decimation factor"); 500 (200 kS/s) works.
- **Windows transmitter set-up error** "Radio … is not of the specified platform 'N200/N210/USRP2'"
  at the first transmission, although `findsdru` listed the radio. Restarting MATLAB and
  power-cycling the N210 preceded recovery; which step was decisive was not determined. Five
  attempts in the thesis failed this way before any packet was sent (Appendix A of the thesis).
