package main

import (
	"html/template"
	"io"
	"path/filepath"
	"testing"
)

func TestTemplatesParse(t *testing.T) {
	tmplDir := filepath.Join("templates")
	pages := []string{"configure", "environment", "index", "new_environment"}
	for _, page := range pages {
		t.Run(page, func(t *testing.T) {
			_, err := template.New("").Funcs(funcMap).ParseFiles(
				filepath.Join(tmplDir, "layout.html"),
				filepath.Join(tmplDir, page+".html"),
			)
			if err != nil {
				t.Fatalf("parse %s template: %v", page, err)
			}
		})
	}
}

// TestConfigureTemplateExecutes catches execute-time errors ParseFiles alone
// cannot (a bad field reference inside a {{range}}, e.g. .DefaultImages
// instead of $.DefaultImages) across the states the wizard actually renders:
// a brand-new environment (every map field nil/empty) and one already
// carrying saved blocks, for both platforms.
func TestConfigureTemplateExecutes(t *testing.T) {
	tmpl, err := template.New("").Funcs(funcMap).ParseFiles(
		filepath.Join("templates", "layout.html"),
		filepath.Join("templates", "configure.html"),
	)
	if err != nil {
		t.Fatalf("parse: %v", err)
	}

	savedCfg := Config{
		PmmServers: map[string]PmmServerConfig{
			"pmm-server": {PmmServerImage: "percona/pmm-server:3.0.0", EnableSep: true, SepImage: "ghcr.io/plebioda/sep:custom-tag"},
		},
		PmmBareClients: map[string]PmmBareClientConfig{
			"pmm-client-node01": {Image: "ghcr.io/plebioda/pmm-client-node:3"},
		},
		Clusters: map[string]ClusterConfig{
			"cl01": {PsmdbImage: "percona/percona-server-mongodb:7.0.14-8", PmmClientImage: "percona/pmm-client:3.0.0"},
		},
	}

	cases := []struct {
		name string
		data ConfigureData
	}{
		{"docker fresh", ConfigureData{Platform: "docker", Config: Config{}, DefaultImages: defaultImages}},
		{"chaos fresh", ConfigureData{Platform: "chaos", Config: Config{}, DefaultImages: defaultImages}},
		{"docker with saved blocks", ConfigureData{
			Platform:             "docker",
			Config:               savedCfg,
			DefaultImages:        defaultImages,
			SortedPmmServers:     sortedPmmServers(savedCfg.PmmServers),
			SortedPmmBareClients: sortedPmmBareClients(savedCfg.PmmBareClients),
			SortedClusters:       sortedClusters(savedCfg.Clusters),
		}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if err := tmpl.ExecuteTemplate(io.Discard, "layout", c.data); err != nil {
				t.Fatalf("execute: %v", err)
			}
		})
	}
}
