-- Nightly renamed these functions (the old names go away in 0.15), but plugins
-- from nixpkgs still call the old names and print a deprecation warning:
--   vim.uri_from_fname: copilot.lua 3.2.9 (fixed upstream in e32af8b, unreleased)
--   vim.F.if_nil:       nvim-web-devicons
-- Defining the old names as plain aliases skips the warning and keeps those
-- plugins working past 0.15. Delete this file once the plugins catch up.

if vim.uri then
	for old, new in pairs({
		uri_decode = "decode",
		uri_encode = "encode",
		uri_from_bufnr = "from_buf",
		uri_from_fname = "from_fname",
		uri_to_bufnr = "to_buf",
		uri_to_fname = "to_fname",
	}) do
		vim[old] = vim.uri[new]
	end
end

if vim.nonnil then
	vim.F.if_nil = vim.nonnil
end
