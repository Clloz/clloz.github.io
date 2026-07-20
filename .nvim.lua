local astro_config = vim.fs.find({ "astro.config.mjs", "astro.config.ts", "astro.config.js" }, {
	upward = true,
	path = vim.fn.getcwd(),
})[1]

if astro_config then
	vim.lsp.config("vtsls", {
		root_dir = vim.fs.dirname(astro_config),
	})
end
