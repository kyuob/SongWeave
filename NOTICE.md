# Component inventory

SongWeave, its local audio tools, LyricSplice and the bundled Astra skill are distributed under the [MIT License](LICENSE). Copyright © 2026 kyuob. The license applies to this project's own code and documentation. External dependencies retain their own terms.

The separate installer builds [acestep.cpp](https://github.com/ServeurpersoCom/acestep.cpp/tree/dea01b490beb0a58dfd6d4b8d37bfb8392236176) from a pinned revision with its ggml submodule at `9b044a1dabb929ba14444fab3fdff5ddebe067ee`. The installer places their license files alongside the local tools. The model files come from the [pinned GGUF collection](https://huggingface.co/Serveurperso/ACE-Step-1.5-GGUF/tree/666ac70204440867d8c01ba4b119cc79c95b370a). See [SHA-256 values](setup/models.sha256). Verify the terms of each external component, including model weights, separately before redistribution.

No external engine executable or weights are in this archive. macOS frameworks are provided by the system. The optional Astra workflow requires separate access. Product and service names identify the integration.
