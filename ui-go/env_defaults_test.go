package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLoadDefaultImagesFromEnvFile(t *testing.T) {
	saved := defaultImages
	defer func() { defaultImages = saved }()
	defaultImages = DefaultImages{
		PmmServer:  "fallback-pmm-server",
		Sep:        "fallback-sep",
		BareClient: "fallback-bare-client",
		PmmClient:  "fallback-pmm-client",
	}

	dir := t.TempDir()
	envPath := filepath.Join(dir, ".env")
	content := "# comment line\n" +
		"\n" +
		"PMM_SERVER_IMAGE=perconalab/pmm-server-fb:PR-1234-abcdef\n" +
		"SEP_IMAGE=\"ghcr.io/plebioda/sep:custom-tag\"\n" +
		"PMM_BARE_CLIENT_IMAGE='ghcr.io/plebioda/pmm-client-node-rocky:3'\n" +
		"UNRELATED_KEY=ignored\n"
	if err := os.WriteFile(envPath, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}

	loadDefaultImagesFromEnvFile(envPath)

	if got := defaultImages.PmmServer; got != "perconalab/pmm-server-fb:PR-1234-abcdef" {
		t.Errorf("PmmServer = %q", got)
	}
	if got := defaultImages.Sep; got != "ghcr.io/plebioda/sep:custom-tag" {
		t.Errorf("Sep = %q, want unquoted value", got)
	}
	if got := defaultImages.BareClient; got != "ghcr.io/plebioda/pmm-client-node-rocky:3" {
		t.Errorf("BareClient = %q, want unquoted value", got)
	}
	// PMM_CLIENT_IMAGE was not set in the file, so the fallback survives.
	if got := defaultImages.PmmClient; got != "fallback-pmm-client" {
		t.Errorf("PmmClient = %q, want fallback preserved", got)
	}
}

func TestLoadDefaultImagesFromEnvFileMissingFileKeepsFallbacks(t *testing.T) {
	saved := defaultImages
	defer func() { defaultImages = saved }()
	defaultImages = DefaultImages{PmmServer: "sentinel"}

	loadDefaultImagesFromEnvFile(filepath.Join(t.TempDir(), "does-not-exist.env"))

	if defaultImages.PmmServer != "sentinel" {
		t.Errorf("expected fallback preserved when .env is missing, got %q", defaultImages.PmmServer)
	}
}

func TestSplitImageNamespaceAndTag(t *testing.T) {
	cases := []struct {
		image, defNs, wantNs, wantTag string
	}{
		{"perconalab/pmm-server-fb:PR-4571-a08488b", "percona", "perconalab", "PR-4571-a08488b"},
		{"percona/pmm-client:latest", "percona", "percona", "latest"},
		{"ghcr.io/plebioda/sep:PMM-15347-om-integration-v2", "percona", "ghcr.io/plebioda", "PMM-15347-om-integration-v2"},
		{"", "percona", "percona", ""},
	}
	for _, c := range cases {
		if got := splitImageNamespace(c.image, c.defNs); got != c.wantNs {
			t.Errorf("splitImageNamespace(%q) = %q, want %q", c.image, got, c.wantNs)
		}
		if got := splitImageTag(c.image); got != c.wantTag {
			t.Errorf("splitImageTag(%q) = %q, want %q", c.image, got, c.wantTag)
		}
	}
}
