extends RefCounted

# Godot exposes local addresses, but not their IPv4 subnet masks.
# Query Windows once per address change, away from the render thread.
const WINDOWS_MASK_COMMAND := """
[System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.IPv4Mask } |
ForEach-Object { $_.Address.ToString() + ' ' + $_.IPv4Mask.ToString() }
"""


static func ipv4_addresses() -> PackedStringArray:
	var addresses := PackedStringArray(["127.0.0.1"])
	for address in IP.get_local_addresses():
		if address.is_valid_ip_address() and not ":" in address and not address.begins_with("127.") and address != "0.0.0.0":
			if not addresses.has(address):
				addresses.append(address)
	addresses.sort()
	return addresses


static func windows_masks() -> Dictionary:
	var masks := {}
	var output := []
	var result := OS.execute("powershell.exe", ["-NoLogo", "-NoProfile", "-NonInteractive",
		"-Command", WINDOWS_MASK_COMMAND], output)
	if result != 0 or output.is_empty():
		return masks
	for line in str(output[0]).split("\n", false):
		var parts := line.strip_edges().split(" ", false)
		if parts.size() == 2 and parts[0].is_valid_ip_address() and parts[1].is_valid_ip_address():
			masks[parts[0]] = parts[1]
	return masks


static func subnet_broadcast(address: String, mask: String) -> String:
	if mask.is_empty():
		return ""
	var ip := address.split(".")
	var bits := mask.split(".")
	if ip.size() != 4 or bits.size() != 4 or int(bits[3]) >= 254:
		return ""
	var result := PackedStringArray()
	for i in range(4):
		result.append(str(int(ip[i]) | (255 ^ int(bits[i]))))
	return ".".join(result)
