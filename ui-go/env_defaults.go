package main

import (
	"bufio"
	"os"
	"strings"
)

// DefaultImages holds the project-wide default image for each component the
// wizard can create a fresh block for. Populated from the repo-root .env
// file (PMM_SERVER_IMAGE, SEP_IMAGE, PMM_BARE_CLIENT_IMAGE, PMM_CLIENT_IMAGE),
// falling back to these hardcoded values for any key .env does not set -
// the same values the wizard hardcoded before .env support existed, so a
// checkout with no .env behaves exactly as before.
type DefaultImages struct {
	PmmServer  string `json:"pmmServer"`
	Sep        string `json:"sep"`
	BareClient string `json:"bareClient"`
	PmmClient  string `json:"pmmClient"`
}

var defaultImages = DefaultImages{
	PmmServer:  "percona/pmm-server:latest",
	Sep:        "ghcr.io/plebioda/sep:PMM-15347-om-integration-v2",
	BareClient: "ghcr.io/plebioda/pmm-client-node:3",
	PmmClient:  "percona/pmm-client:latest",
}

// loadDefaultImagesFromEnvFile overrides defaultImages with values from a
// plain KEY=VALUE .env file, one assignment per line ('#' comments and blank
// lines skipped, no variable expansion or export support needed here). A
// missing file is not an error - it just means every default stays at its
// hardcoded fallback.
func loadDefaultImagesFromEnvFile(path string) {
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		key, val, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		key = strings.TrimSpace(key)
		val = strings.Trim(strings.TrimSpace(val), `"'`)
		if val == "" {
			continue
		}
		switch key {
		case "PMM_SERVER_IMAGE":
			defaultImages.PmmServer = val
		case "SEP_IMAGE":
			defaultImages.Sep = val
		case "PMM_BARE_CLIENT_IMAGE":
			defaultImages.BareClient = val
		case "PMM_CLIENT_IMAGE":
			defaultImages.PmmClient = val
		}
	}
}

// splitImageNamespace mirrors the "imageNamespace" template func: the part
// of an image reference before the last "/", excluding the tag - "percona"
// for "percona/pmm-server:latest", def when image has no namespace segment.
func splitImageNamespace(image, def string) string {
	if image == "" {
		return def
	}
	withoutTag := image
	if idx := strings.LastIndex(withoutTag, ":"); idx >= 0 && idx > strings.LastIndex(withoutTag, "/") {
		withoutTag = withoutTag[:idx]
	}
	if idx := strings.LastIndex(withoutTag, "/"); idx >= 0 {
		return withoutTag[:idx]
	}
	return def
}

// splitImageTag mirrors the "imageTag" template func: the part of an image
// reference after the last ":", or the whole string when there is none.
func splitImageTag(image string) string {
	if image == "" {
		return ""
	}
	if idx := strings.LastIndex(image, ":"); idx >= 0 && idx < len(image)-1 {
		return image[idx+1:]
	}
	return image
}
