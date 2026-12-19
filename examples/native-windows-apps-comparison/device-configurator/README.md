# Device Configurator

Finds serial ports and HID devices (USB devices without a driver of their own), and talks to one.

**Original:** the device configurator of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/device-configurator)).
The settings, the recordings of the simulated devices and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/device-configurator
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/device-configurator

## Never tried with hardware

**The part that opens a real port or HID device, and reads from and writes to it, has never been used
with a device.** It was written from the documentation of the Windows API
(`host/src/Devices.cpp`). Only these parts of it were run: listing the devices of one computer, and
reading, writing, time limits and stopping, with a named pipe in place of a device. Expect mistakes,
and try it first with a device that can't be damaged.

The app starts with simulated devices and only lists your own after you turn on **My real devices**.
Listing opens none of them: names and numbers come from what Windows has stored.

## Without hardware

The echo device returns what it gets. The other simulated ones are recordings, in `Simulation.roc`:
what the app sends, and what the device answered. Anything else gets no answer. With the checkboxes
under **Plugged in** you can pull one out while it is in use.

Try `PING` with the adapter COM7, then **Flush output**, **Read** (which finds nothing) and **Listen**.
The recording ends with the cable being pulled out.

## With hardware

Choose a port, check the settings, then **Apply & connect**. Opening a port restarts some boards.

For HID, set `allowed_hid` in `main.roc` to the numbers of your device. The app refuses all others, so
that nobody sends something to the keyboard by accident. A report starts with its ID, or 00, and needs
its full length.

## How it works

The platform module `Devices` lists, opens and uses devices. Each open one has a thread in the host.

```roc
Devices.watch!(configurator, watch_id)                     # DevicesFound, now and after every change
Devices.open!(configurator, connection_id, SerialPort(settings))
Devices.run!(connection_id, Exchange(bytes))               # DeviceAnswer(Received(reply)), or TimedOut
```

The simulation takes the same commands and its answers arrive as the same `DeviceAnswer` message. So
the tests go through everything in Roc that a real device would use.

The log keeps the newest 256 rows in a [`QtList`](../../../README.md#long-lists-qtlist): a new row
goes in at the top and the oldest goes, and QML hears of those two rows. With a plain `List`, every
row would have moved down one place, and all of them would have been sent again.

Qt has a module for serial ports, `QtSerialPort`, but the Qt used here doesn't include it, and it has
none for HID. So both use the Windows API.

## Compared with the original

| | Here | Original |
| --- | --- | --- |
| Interface | QML, six files | in `src/main.roc` |
| Connection | stays in the host, with a number | a value in Roc, that tasks take and give back |
| Simulated devices | in the app, also outside of tests | the echo device in the app, the others only in tests |
| Plugging in and out | the list is sent again | events with the device |
| What may be opened | a check in the app's code | `Grants`, which the platform enforces |
| A wrong report size | the connection stays open | the connection is closed |

With the original's grants no part of the app, nor a package it uses, can open anything else. Here that
is up to the app. And a connection that is a value makes it a type error in the original to use one
that is closed.

## What is missing

- Lines other than DTR and RTS, like CTS and DSR, and errors such as a wrong parity bit.
- Ports that Windows lists without the usual device interface, as some old drivers do.
- Resizable panes.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/device-configurator
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/device-configurator
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/device-configurator
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/device-configurator

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\device-configurator.exe`.

Nothing more. Qt Serial Port is not used: `Devices` talks to serial ports and HID devices through the Windows API
(`host/src/Devices.cpp`), and the app starts with simulated devices.
