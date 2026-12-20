// Standalone simulation bench for the Alveo U50C `mxrt_personality` wrapper.
//
// Default mode (boot_mode = 0):
//   Boots the 4 KB loadable Boot ROM (`platforms/u50c/boot_rom_{even,odd}.hex`),
//   runs the built-in 68EC030 self-test kernel (SMC, VBR+TRAP #0, bitfields,
//   64-bit MULU/DIVU, cache stress), and checks exact bit-for-bit silicon
//   signatures:
//     verdict == 8'hAA, cycles == 280110, bus_ops == 172153,
//     digest == 32'hD7D882A3, pc_crc == 32'h160C28DD, st_crc == 32'hC8F26AF4.
//
// Optional host-loaded binary mode (+BIN=<path.bin> +EXPECT_DIGEST=<hex>):
//   Streams a flat big-endian 68030 binary into Fast RAM ($0800_0000) via the
//   exact BAR0 doorbell protocol (0x9004/0x9008), sets boot_mode = 1, runs to
//   completion, and prints verdict, cycles, digest, PC CRC, store CRC, and SMC.

`timescale 1ns/1ps

module tb_u50c_boot;
    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    reg         we = 1'b0;
    reg  [15:0] waddr = 16'd0;
    reg  [31:0] wdata = 32'd0;
    reg  [15:0] raddr_a = 16'd0;
    wire [31:0] rdata_a;
    wire [31:0] rdata_b;
    wire        quiesced;

    always #5 clk = ~clk;

    mxrt_personality dut (
        .clk      (clk),
        .cpu_clk  (clk),
        .rst_n    (rst_n),
        .raddr_a  (raddr_a),
        .rdata_a  (rdata_a),
        .raddr_b  (16'd0),
        .rdata_b  (rdata_b),
        .we       (we),
        .waddr    (waddr),
        .wdata    (wdata),
        .quiesced (quiesced)
    );

    task automatic bar_write(input [15:0] addr, input [31:0] val);
        begin
            @(negedge clk);
            waddr = addr;
            wdata = val;
            we    = 1'b1;
            @(negedge clk);
            we    = 1'b0;
        end
    endtask

    task automatic bar_read(input [15:0] addr, output [31:0] val);
        begin
            raddr_a = addr;
            #1;
            val = rdata_a;
        end
    endtask

    task automatic read_view(input [3:0] v, input bit run_bit, input bit bmode, output [31:0] val);
        begin
            bar_write(16'h9000, {24'd0, v, 2'd0, bmode, run_bit});
            @(posedge clk);
            bar_read(16'h0510, val);
        end
    endtask

    reg [1023:0] bin_path;
    reg [31:0]   expect_digest;
    reg          have_bin;
    reg          have_expect;
    integer      fd, nbytes, widx;
    reg [7:0]    b0, b1, b2, b3;
    reg [31:0]   word32, magic, status, cycles, bus_ops, digest, pc_crc, st_crc, smc_cnt;
    integer      poll;
    integer      max_polls;

    initial begin
        have_bin    = $value$plusargs("BIN=%s", bin_path);
        have_expect = $value$plusargs("EXPECT_DIGEST=%h", expect_digest);
        if (!$value$plusargs("MAX_POLLS=%d", max_polls))
            max_polls = 200000;

        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (8) @(posedge clk);

        // Verify shell fingerprint and CPU magic
        bar_read(16'h0500, magic);
        if (magic !== 32'h6803_0001)
            $fatal(1, "Unexpected personality ID 0x%08x (want 0x68030001)", magic);

        if (have_bin) begin
            fd = $fopen(bin_path, "rb");
            if (fd == 0)
                $fatal(1, "Failed to open binary %0s", bin_path);
            bar_write(16'h9004, 32'd0); // host_addr = 0 ($0800_0000)
            widx = 0;
            while (!$feof(fd)) begin
                b0 = 8'd0; b1 = 8'd0; b2 = 8'd0; b3 = 8'd0;
                nbytes = $fread(b0, fd);
                if (nbytes > 0) begin
                    nbytes = $fread(b1, fd);
                    nbytes = $fread(b2, fd);
                    nbytes = $fread(b3, fd);
                    word32 = {b0, b1, b2, b3};
                    bar_write(16'h9008, word32);
                    // Wait for 2-phase CDC write handshake (host_busy = 0x0514 bit 2) to clear
                    begin : wait_host_wr
                        reg [31:0] hs;
                        repeat (2) @(posedge clk);
                        bar_read(16'h0514, hs);
                        while (hs[2]) begin
                            @(posedge clk);
                            bar_read(16'h0514, hs);
                        end
                    end
                    widx = widx + 1;
                end
            end
            $fclose(fd);
            $display("Loaded %0d 32-bit words from %0s", widx, bin_path);
            // Release CPU in host-loaded mode (boot_mode = 1, run = 1, view = 6)
            bar_write(16'h9000, 32'h0000_0063);
        end else begin
            // Release CPU in built-in self-test mode (boot_mode = 0, run = 1, view = 6)
            bar_write(16'h9000, 32'h0000_0061);
        end

        status = 32'd0;
        for (poll = 0; poll < max_polls; poll = poll + 1) begin
            repeat (16) @(posedge clk);
            bar_read(16'h0510, status);
            if (status[4]) // done bit
                poll = max_polls;
        end

        if (!status[4])
            $fatal(1, "Timeout waiting for completion (status=0x%08x)", status);

        read_view(4'd0,  1'b1, have_bin, magic);
        read_view(4'd1,  1'b1, have_bin, bus_ops);
        read_view(4'd5,  1'b1, have_bin, cycles);
        read_view(4'd8,  1'b1, have_bin, digest);
        read_view(4'd12, 1'b1, have_bin, pc_crc);
        read_view(4'd13, 1'b1, have_bin, st_crc);
        read_view(4'd15, 1'b1, have_bin, smc_cnt);

        $display("U50C_SIM magic=0x%08x verdict=0x%02x cycles=%0d bus_ops=%0d digest=0x%08x pc_crc=0x%08x st_crc=0x%08x smc=%0d",
                 magic, status[31:24], cycles, bus_ops, digest, pc_crc, st_crc, smc_cnt);

        if (status[31:24] !== 8'hAA)
            $fatal(1, "Unexpected verdict 0x%02x (want 0xAA)", status[31:24]);

        if (!have_bin) begin
            if (cycles  !== 32'd280110)   $fatal(1, "Boot cycles=%0d want 280110", cycles);
            if (bus_ops !== 32'd172153)   $fatal(1, "Boot bus_ops=%0d want 172153", bus_ops);
            if (digest  !== 32'hD7D882A3) $fatal(1, "Boot digest=0x%08x want 0xD7D882A3", digest);
            if (pc_crc  !== 32'h160C28DD) $fatal(1, "Boot pc_crc=0x%08x want 0x160C28DD", pc_crc);
            if (st_crc  !== 32'hC8F26AF4) $fatal(1, "Boot st_crc=0x%08x want 0xC8F26AF4", st_crc);
            $display("PASS: tb_u50c_boot (exact 195 MHz silicon signature matched: 280110 cycles, digest=0xd7d882a3)");
        end else begin
            if (have_expect && digest !== expect_digest)
                $fatal(1, "Digest mismatch: got 0x%08x expected 0x%08x", digest, expect_digest);
            $display("PASS: tb_u50c_boot host binary %0s (cycles=%0d, digest=0x%08x)", bin_path, cycles, digest);
        end
        $finish;
    end
endmodule
