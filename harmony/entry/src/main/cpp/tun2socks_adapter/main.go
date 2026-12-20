// tun2socks adapter for v2rayNG HarmonyOS.
//
// Bridges the HarmonyOS VPN TUN file descriptor to the local SOCKS5 inbound of
// the bundled Xray core. Built as a Go c-shared library (libtun2socks.so) with
// the ohos-go toolchain (GOOS=openharmony GOARCH=arm64).
//
// Adapted from the GPL-3.0 HarmonyOS client "Hey" (popsiclelmlm/Hey),
// entry/src/main/cpp/tun2socks_adapter/main.go, which in turn uses
// xjasonlyu/tun2socks v2 and the gVisor netstack. See
// harmony/scripts/build-tun2socks.ps1 for the required gVisor fdbased patch
// (HarmonyOS VPN fds reject Fstat).
package main

/*
#include <stdint.h>
*/
import "C"

import (
	"flag"
	"fmt"
	"os"
	"os/signal"
	"sync/atomic"
	"syscall"

	"github.com/xjasonlyu/tun2socks/v2/engine"
	"github.com/xjasonlyu/tun2socks/v2/tunnel/statistic"
)

var running atomic.Bool

//export V2RayNGTunStart
func V2RayNGTunStart(tunFd C.int, socksHost *C.char, socksPort C.int, mtu C.int) C.int {
	host := C.GoString(socksHost)
	if err := startTun2Socks(int(tunFd), host, int(socksPort), int(mtu)); err != nil {
		return -1
	}
	return 0
}

//export V2RayNGTunStop
func V2RayNGTunStop() {
	stopTun2Socks()
}

//export V2RayNGTunUpload
func V2RayNGTunUpload() C.int64_t {
	return C.int64_t(statistic.DefaultManager.Snapshot().UploadTotal)
}

//export V2RayNGTunDownload
func V2RayNGTunDownload() C.int64_t {
	return C.int64_t(statistic.DefaultManager.Snapshot().DownloadTotal)
}

//export V2RayNGTunRunning
func V2RayNGTunRunning() C.int {
	if running.Load() {
		return 1
	}
	return 0
}

func main() {
	tunFd := flag.Int("tun-fd", -1, "inherited TUN fd")
	socksHost := flag.String("socks-host", "127.0.0.1", "SOCKS host")
	socksPort := flag.Int("socks-port", 10808, "SOCKS port")
	mtu := flag.Int("mtu", 1500, "TUN MTU")
	flag.Parse()

	if err := startTun2Socks(*tunFd, *socksHost, *socksPort, *mtu); err != nil {
		fmt.Fprintln(os.Stderr, err.Error())
		os.Exit(1)
	}

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	<-sigCh
	stopTun2Socks()
}

func startTun2Socks(tunFd int, socksHost string, socksPort int, mtu int) error {
	if running.Load() {
		return nil
	}
	if tunFd < 0 || socksHost == "" || socksPort <= 0 || mtu <= 0 {
		return fmt.Errorf("invalid tun2socks arguments: tunFd=%d host=%q port=%d mtu=%d", tunFd, socksHost, socksPort, mtu)
	}

	engine.Insert(&engine.Key{
		MTU:                       mtu,
		Device:                    fmt.Sprintf("fd://%d", tunFd),
		Proxy:                     fmt.Sprintf("socks5://%s:%d", socksHost, socksPort),
		LogLevel:                  "warn",
		TCPModerateReceiveBuffer:  true,
	})
	engine.Start()
	running.Store(true)
	return nil
}

func stopTun2Socks() {
	if running.Swap(false) {
		engine.Stop()
	}
}
