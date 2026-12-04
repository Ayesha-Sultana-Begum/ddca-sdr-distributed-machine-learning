% check_sdru_properties  SOFTWARE ONLY. Reads class metadata and builds
% System objects WITHOUT calling step/info/setup, so no radio is contacted.
mc = ?comm.SDRuReceiver; names = {mc.PropertyList.Name};
fprintf('ReceiveAntennaPort property exists: %d\n', any(strcmp(names,'ReceiveAntennaPort')));
mt = ?comm.SDRuTransmitter; tn = {mt.PropertyList.Name};
fprintf('Transmitter antenna-like properties: [%s]\n', strjoin(tn(contains(tn,'ntenna','IgnoreCase',true)), ', '));
rx = comm.SDRuReceiver('Platform','N200/N210/USRP2','IPAddress','192.168.10.2');
fprintf('Default ReceiveAntennaPort: %s\n', string(rx.ReceiveAntennaPort));
fprintf('Default RX LocalOscillatorOffset: %s\n', mat2str(rx.LocalOscillatorOffset));
rx2 = comm.SDRuReceiver('Platform','N200/N210/USRP2','IPAddress','192.168.10.2','ReceiveAntennaPort','TX/RX');
fprintf('Accepted ReceiveAntennaPort=%s, isLocked=%d (not set up)\n', string(rx2.ReceiveAntennaPort), isLocked(rx2));
tx = comm.SDRuTransmitter('Platform','N200/N210/USRP2','IPAddress','192.168.10.2');
fprintf('TX default LocalOscillatorOffset: %s, EnableBurstMode: %d\n', mat2str(tx.LocalOscillatorOffset), tx.EnableBurstMode);
delete(rx); delete(rx2); delete(tx);
