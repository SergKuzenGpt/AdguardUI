// Standalone signature check for Entware. No network or configuration writes.
package main

import (
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/pem"
	"fmt"
	"io"
	"os"
	"runtime"
)

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
func digest(path string) []byte {
	f, err := os.Open(path)
	check(err)
	defer f.Close()
	h := sha256.New()
	_, err = io.Copy(h, f)
	check(err)
	return h.Sum(nil)
}

func main() {
	if len(os.Args) >= 3 && os.Args[1] == "sum" {
		for _, path := range os.Args[2:] {
			fmt.Printf("%x  %s\n", digest(path), path)
		}
		return
	}
	if len(os.Args) == 2 && os.Args[1] == "arch" {
		fmt.Println(runtime.GOARCH)
		return
	}
	if len(os.Args) != 4 {
		os.Exit(2)
	}
	raw, err := os.ReadFile(os.Args[1])
	check(err)
	block, _ := pem.Decode(raw)
	if block == nil || block.Type != "PUBLIC KEY" {
		os.Exit(1)
	}
	pub, err := x509.ParsePKIXPublicKey(block.Bytes)
	check(err)
	key, ok := pub.(*rsa.PublicKey)
	if !ok || key.N.BitLen() < 2048 {
		os.Exit(1)
	}
	sig, err := os.ReadFile(os.Args[2])
	check(err)
	check(rsa.VerifyPKCS1v15(key, crypto.SHA256, digest(os.Args[3]), sig))
}
