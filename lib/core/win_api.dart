// Raw Win32 / NVML bindings through dart:ffi (no extra packages, so no version drift).
import 'dart:ffi';
import 'package:ffi/ffi.dart';

final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
final DynamicLibrary _gdi32 = DynamicLibrary.open('gdi32.dll');
final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
final DynamicLibrary _iphlpapi = DynamicLibrary.open('iphlpapi.dll');
final DynamicLibrary _ntdll = DynamicLibrary.open('ntdll.dll');

// ----- user32 -----
final int Function(int) getDC = _user32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GetDC');
final int Function(int, int) releaseDC =
    _user32.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('ReleaseDC');
final int Function(int) getSystemMetrics =
    _user32.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');
final int Function(Pointer<Int32>) getCursorPos =
    _user32.lookupFunction<Int32 Function(Pointer<Int32>), int Function(Pointer<Int32>)>('GetCursorPos');
final int Function(int, Pointer<Uint8>, int) sendInput = _user32.lookupFunction<
    Uint32 Function(Uint32, Pointer<Uint8>, Int32), int Function(int, Pointer<Uint8>, int)>('SendInput');
final int Function(int, Pointer, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Int32>, IntPtr)>>, int)
    enumDisplayMonitors = _user32.lookupFunction<
        Int32 Function(IntPtr, Pointer, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Int32>, IntPtr)>>, IntPtr),
        int Function(int, Pointer, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Int32>, IntPtr)>>, int)>(
      'EnumDisplayMonitors');
final int Function(int, Pointer<Utf16>, Pointer<Utf16>, int) messageBox = _user32.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, int)>('MessageBoxW');

// ----- gdi32 -----
final int Function(int) createCompatibleDC =
    _gdi32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('CreateCompatibleDC');
final int Function(int, int, int) createCompatibleBitmap = _gdi32
    .lookupFunction<IntPtr Function(IntPtr, Int32, Int32), int Function(int, int, int)>('CreateCompatibleBitmap');
final int Function(int, int) selectObject =
    _gdi32.lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>('SelectObject');
final int Function(int) deleteObject = _gdi32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteObject');
final int Function(int) deleteDC = _gdi32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');
final int Function(int, int) setStretchBltMode =
    _gdi32.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('SetStretchBltMode');
final int Function(int, int, int, int, int, int, int, int, int, int, int) stretchBlt = _gdi32.lookupFunction<
    Int32 Function(IntPtr, Int32, Int32, Int32, Int32, IntPtr, Int32, Int32, Int32, Int32, Uint32),
    int Function(int, int, int, int, int, int, int, int, int, int, int)>('StretchBlt');
final int Function(int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int) getDIBits = _gdi32.lookupFunction<
    Int32 Function(IntPtr, IntPtr, Uint32, Uint32, Pointer<Uint8>, Pointer<Uint8>, Uint32),
    int Function(int, int, int, int, Pointer<Uint8>, Pointer<Uint8>, int)>('GetDIBits');
final int Function(int, int, int) createPen =
    _gdi32.lookupFunction<IntPtr Function(Int32, Int32, Uint32), int Function(int, int, int)>('CreatePen');
final int Function(int, int, int, int, int) ellipse = _gdi32
    .lookupFunction<Int32 Function(IntPtr, Int32, Int32, Int32, Int32), int Function(int, int, int, int, int)>('Ellipse');
final int Function(int) getStockObject =
    _gdi32.lookupFunction<IntPtr Function(Int32), int Function(int)>('GetStockObject');

// ----- kernel32 -----
final int Function(Pointer<Uint8>) globalMemoryStatusEx =
    _kernel32.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('GlobalMemoryStatusEx');
final int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>) getDiskFreeSpaceEx =
    _kernel32.lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
        int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)>('GetDiskFreeSpaceExW');
final int Function() getLogicalDrives = _kernel32.lookupFunction<Uint32 Function(), int Function()>('GetLogicalDrives');
final int Function(Pointer<Utf16>) getDriveType =
    _kernel32.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetDriveTypeW');
final int Function() getTickCount64 = _kernel32.lookupFunction<Uint64 Function(), int Function()>('GetTickCount64');
final int Function(Pointer<Uint8>) getSystemPowerStatus =
    _kernel32.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('GetSystemPowerStatus');
final int Function(Pointer<Utf16>, int, int, Pointer, int, int, int) createFile = _kernel32.lookupFunction<
    IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer, Uint32, Uint32, IntPtr),
    int Function(Pointer<Utf16>, int, int, Pointer, int, int, int)>('CreateFileW');
final int Function(int, int, Pointer, int, Pointer, int, Pointer<Uint32>, Pointer) deviceIoControl =
    _kernel32.lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer, Uint32, Pointer, Uint32, Pointer<Uint32>, Pointer),
        int Function(int, int, Pointer, int, Pointer, int, Pointer<Uint32>, Pointer)>('DeviceIoControl');
final int Function(int) closeHandle = _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

// ----- iphlpapi / ntdll -----
final int Function(Pointer<Uint8>, Pointer<Uint32>, int) getIfTable = _iphlpapi.lookupFunction<
    Uint32 Function(Pointer<Uint8>, Pointer<Uint32>, Int32),
    int Function(Pointer<Uint8>, Pointer<Uint32>, int)>('GetIfTable');
final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>) ntQuerySystemInformation = _ntdll.lookupFunction<
    Int32 Function(Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>),
    int Function(int, Pointer<Uint8>, int, Pointer<Uint32>)>('NtQuerySystemInformation');
