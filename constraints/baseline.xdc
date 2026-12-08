# Provisional OOC reference clock. No package pins or board I/O constraints.
create_clock -name clk -period 10.000 [get_ports clk]
