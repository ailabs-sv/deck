/// The Bluetooth implementation of [DeckLink] for both ends.
library;

import 'package:deck_protocol/deck_protocol.dart';

import 'src/ble_radio.dart';
import 'src/host_link.dart';
import 'src/phone_link.dart';

/// Phone side: scans for the Mac, connects, reconnects.
DeckLink createPhoneLink() => PhoneLink(BlePhoneRadio());

/// Mac side: advertises and serves one phone at a time.
DeckLink createHostLink() => HostLink(BleHostRadio());
