// Exercise a store snoop or one-cycle maintenance request during a two-beat
// refill. Drive only public cache ports. The CPU holds stores until accepted.
`timescale 1ns/1ps
module tb_cache_races;
    reg clk = 0, reset_n = 0;
    always #5 clk = !clk;
    reg valid = 0, wr = 0, prog = 0, clear_all = 0, clear_entry = 0;
    reg [31:0] addr, target, base;
    reg [1:0] size = 2;
    wire ready, done, err, quick, bridge, hit;
    wire [31:0] reply, direct;
    wire [15:0] word_out;
    wire [66:0] line_out;
    wire request, write_mem, burst;
    wire [24:0] physical;
    wire [3:0] lanes;
    wire [31:0] data_out;
    reg [31:0] ram [0:3];
    reg [31:0] hi, lo;
    integer delay_left = 0, reads = 0, writes = 0, cases = 0;
    integer phase, kind, bank, slot, before_reads, before_writes;
    reg [31:0] want;
    reg guard = 0;
    wire mem_ready = delay_left == 0;
    m68k_cache_subsys dut (
`ifdef FABIM68K_BEAT_PORT
        .req_beat_i({1'b0, addr[12:4]} + {9'd0, &addr[3:2]}),
`endif
        .clk(clk), .ext_por_n(reset_n), .cpu_reset_n(reset_n),
        .slave_reset(1'b0), .passive_mode(1'b0), .ovl_state(1'b0),
        .z2_fast_mb(4'd8), .z2_slot_mode(1'b0), .z2_slot_mask(8'd0), .local_rom_en(1'b0),
        .cacr_i(32'h3111), .caar_i(target),
        .icache_clear_all(clear_all && prog), .dcache_clear_all(clear_all && !prog),
        .icache_clear_entry(clear_entry && prog), .dcache_clear_entry(clear_entry && !prog),
        .cpu_req_valid(valid), .cpu_req_ready(ready), .cpu_req_write(wr),
        .cpu_req_rmw(1'b0), .cpu_req_size(size), .cpu_req_addr(addr),
        .cpu_req_wdata(32'hdeadc0de), .cpu_req_fc(prog ? 3'd6 : 3'd5),
        .cpu_req_iack_level(3'd0), .cpu_resp_valid(done), .cpu_resp_rdata(reply),
        .cpu_resp_berr(err), .dlb_fast_hit_o(quick), .dlb_fast_rdata_o(direct),
        .fast_req_valid(request), .fast_req_ready(mem_ready), .fast_req_write(write_mem),
        .fast_req_burst4(burst), .fast_req_addr(physical), .fast_req_ben(lanes),
        .fast_req_wdata(data_out), .fast_resp_valid(delay_left == 1),
        .fast_resp_rdata(hi), .fast_resp_rdata_lo(lo),
        .br_req_valid(bridge), .br_req_ready(1'b0), .br_resp_valid(1'b0),
        .br_resp_rdata(32'd0), .br_resp_berr(1'b0), .br_resp_tas_trap(1'b0),
        .br_resp_iack_vector(8'd0), .if_pc_i(target), .if_hit_consume_i(1'b0),
        .if_set_nxt_i(target[12:4]), .req_set_nxt_i(addr[12:4]), .req_valid_nxt_i(valid),
        .if_w_hit_o(hit), .if_word_o(word_out), .if_long_o(line_out)
    );

    // One isolated 16-byte backing line per trial. Sample each beat at
    // acceptance, then introduce four clocks of response latency.
    always @(posedge clk) begin
        if (bridge || err) $fatal(1, "Unexpected bus access");
        if (guard && hit && (word_out !== want[31:16] || line_out[31:0] !== want))
            $fatal(1, "Stale fetch at %h in trial %0d", target, cases);
        if (delay_left != 0) delay_left <= delay_left - 1;
        if (request && mem_ready) begin
            if (physical[24:4] !== {1'b1,base[23:4]}) $fatal(1, "Wrong RAM line %h", physical);
            if (write_mem) begin
                writes <= writes + 1;
                for (integer b = 0; b < 4; b++)
                    if (lanes[b]) ram[physical[3:2]][8*b+:8] <= data_out[8*b+:8];
            end else begin
                if (!burst || physical[2:0] != 0) $fatal(1, "Expected aligned burst");
                reads <= reads + 1;
                hi <= ram[{physical[3],1'b0}];
                lo <= ram[{physical[3],1'b1}];
                delay_left <= 4;
            end
        end
    end

    task automatic read_check(input bit instruction, input [31:0] location, expected);
        reg [31:0] observed;
        begin
            @(negedge clk);
            prog = instruction;
            addr = location;
            valid = 1;
            do @(posedge clk); while (!ready);
            if (quick) begin
                observed = direct;
                @(negedge clk);
                valid = 0;
            end else begin
                @(negedge clk);
                valid = 0;
                while (!done) @(negedge clk);
                observed = reply;
            end
            if (observed !== expected)
                $fatal(1, "Trial %0d read %h got %h expected %h", cases, location, observed, expected);
        end
    endtask

    task automatic interfere;
        begin
            do @(posedge clk); while (!(request && !write_mem && mem_ready));
            repeat (phase) @(posedge clk);
            @(negedge clk);
            if (kind < 2) begin
                prog = 0;
                wr = 1;
                size = kind ? 0 : 2;
                addr = target + (kind ? 1 : 0);
                valid = 1;
                do @(posedge clk); while (!ready);
                if (!quick || reads != before_reads + 2) $fatal(1, "Store ordering");
                @(negedge clk);
                guard = 1;
                valid = 0;
                wr = 0;
                size = 2;
            end else begin
                clear_all = kind == 2;
                clear_entry = kind == 3;
                @(negedge clk);
                clear_all = 0;
                clear_entry = 0;
            end
        end
    endtask

    initial begin
        repeat (100000) @(posedge clk);
        $fatal(1, "Timeout at trial %0d", cases);
    end
    initial begin
        repeat (5) @(negedge clk);
        reset_n = 1;
        for (bank = 0; bank < 2; bank++)
        for (kind = 0; kind < 4; kind++)
        for (slot = 0; slot < 4; slot++)
        for (phase = 0; phase < 16; phase++) begin
            base = 32'h08000000 + 16*cases;
            target = base + 4*slot;
            for (integer i = 0; i < 4; i++) ram[i] = 32'h12345670 + i;
            want = kind == 1 ? 32'h12de5670 + slot : 32'hdeadc0de;
            if (kind < 2) read_check(!bank, target, ram[slot]);
            before_reads = reads;
            before_writes = writes;
            fork
                read_check(bank, base, 32'h12345670);
                interfere();
            join
            if (reads != before_reads + 2) $fatal(1, "Expected full refill");
            if (kind >= 2) begin
                // Change backing data after the original response. A lost
                // clear would return the old line on the next access.
                ram[slot] = want;
                guard = bank;
            end
            read_check(kind < 2 ? 0 : bank, target, want);
            if (kind < 2) begin
                if (writes != before_writes + 1 || ram[slot] !== want || reads != before_reads + 2)
                    $fatal(1, "Bad write-through or D-cache update");
                read_check(1, target, want);
            end
            if (reads != before_reads + 4) $fatal(1, "Missing invalidation/refill");
            repeat (4) @(negedge clk);
            if ((kind < 2 || bank) && (hit !== 1 || word_out !== want[31:16]))
                $fatal(1, "Missing fetch hit");
            guard = 0;
            cases = cases + 1;
        end
        $display("PASS %0d cache races", cases);
        $finish;
    end
endmodule
