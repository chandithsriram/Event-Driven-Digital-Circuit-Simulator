# ======================================================================
#  Event-Driven Digital Circuit Simulator and Execution Tracer
#  Tcl/Tk 8.6  (works in TKCon on Windows)
#  Gates: AND  OR  NOT  NAND  NOR  XOR XNOR
# ======================================================================
package require Tk

# ---------- clean up any previous run (never destroys the TKCon root) --
catch {after cancel $::sim_id}
catch {destroy .sim}
catch {destroy .result}

# ---------- global simulator state ------------------------------------
set ::sim_time    0          ;# current simulation time in ns
set ::event_queue {}         ;# list of {time type params}
set ::gate_type   AND        ;# selected gate
set ::sim_running 0          ;# 1 while running
set ::sim_id      ""         ;# id of the scheduled "after" call
set ::wave_data   {}         ;# result rows: {a b output time}
catch {unset ::wave}
set ::wave(a) {}             ;# waveform points {time value}
set ::wave(b) {}
set ::wave(y) {}
set ::input_a     0
set ::input_b     0
set ::out_value   "-"
set ::time_text   "0 ns"
set ::status_text "Ready"
set ::gate_delay  2          ;# gate propagation delay in ns
set ::event_pause 700        ;# real time (ms) between events
set ::t_max       40         ;# time axis length in ns

# ---------- logic ------------------------------------------------------
proc evaluate_gate {gate a b} {
    switch -- $gate {
        AND     { return [expr {$a && $b}] }
        OR      { return [expr {$a || $b}] }
        NOT     { return [expr {!$a}] }
        NAND    { return [expr {!($a && $b)}] }
        NOR     { return [expr {!($a || $b)}] }
        XOR     { return [expr {$a ^ $b}] }
        XNOR    { return [expr {!($a ^ $b)}] }
        default { error "Unknown gate $gate" }
    }
}

proc sim_combos {gate} {
    if {$gate eq "NOT"} { return {{0 0} {1 0}} }
    return {{0 0} {0 1} {1 0} {1 1}}
}

proc sim_expression {gate} {
    switch -- $gate {
        AND  { return "Y = A AND B" }
        OR   { return "Y = A OR B" }
        NOT  { return "Y = NOT A" }
        NAND { return "Y = NOT (A AND B)" }
        NOR  { return "Y = NOT (A OR B)" }
        XOR  { return "Y = A XOR B" }
        XNOR { return "Y = NOT (A XOR B)" }
    }
}

# ---------- event log --------------------------------------------------
proc sim_log {msg {tag sys}} {
    set w .sim.log.t
    if {![winfo exists $w]} { return }
    $w configure -state normal
    $w insert end "[format {%3d ns} $::sim_time] | $msg\n" $tag
    $w see end
    $w configure -state disabled
}

# ---------- event engine ----------------------------------------------
proc sim_schedule {time type params} {
    lappend ::event_queue [list $time $type $params]
    set ::event_queue [lsort -integer -index 0 $::event_queue]
}

proc sim_reset_state {} {
    if {$::sim_id ne ""} {
        catch {after cancel $::sim_id}
        set ::sim_id ""
    }
    set ::sim_running 0
    set ::event_queue {}
    set ::sim_time 0
    set ::time_text "0 ns"
    set ::wave_data {}
    set ::wave(a) {}
    set ::wave(b) {}
    set ::wave(y) {}
    set ::out_value "-"
    set ::status_text "Ready"
}

proc sim_step {} {
    set ::sim_id ""
    if {!$::sim_running} { return }
    if {[llength $::event_queue] == 0} {
        sim_finish
        return
    }
    set ev [lindex $::event_queue 0]
    set ::event_queue [lrange $::event_queue 1 end]
    lassign $ev t type params
    set ::sim_time $t
    set ::time_text "$t ns"

    switch -- $type {
        INPUT {
            lassign $params a b
            set ::input_a $a
            set ::input_b $b
            lappend ::wave(a) [list $t $a]
            lappend ::wave(b) [list $t $b]
            if {$::gate_type eq "NOT"} { set txt "A=$a" } else { set txt "A=$a B=$b" }
            sim_log "INPUT  event: $txt applied" in
            set y [evaluate_gate $::gate_type $a $b]
            set due [expr {$t + $::gate_delay}]
            sim_schedule $due OUTPUT [list $a $b $y]
            sim_log "scheduled OUTPUT event at $due ns (gate delay $::gate_delay ns)" sys
        }
        OUTPUT {
            lassign $params a b y
            set ::out_value $y
            lappend ::wave(y) [list $t $y]
            lappend ::wave_data [list $a $b $y $t]
            sim_log "OUTPUT event: $::gate_type gate output Y=$y" out
        }
    }
    sim_redraw
    set ::sim_id [after $::event_pause sim_step]
}

proc sim_finish {} {
    set ::sim_running 0
    set ::sim_id ""
    set ::status_text "Simulation finished"
    sim_log "Simulation finished. [llength $::wave_data] result(s) recorded." sys
    sim_update_controls
    sim_redraw
}

# ---------- button actions --------------------------------------------
proc sim_start {} {
    if {$::sim_running} { return }
    sim_reset_state
    if {$::gate_type eq "NOT"} { set ::input_b 0 }
    set ::sim_running 1
    set ::status_text "Running..."
    sim_log "---- Simulation started: $::gate_type gate ----" sys
    set t 0
    foreach combo [sim_combos $::gate_type] {
        sim_schedule $t INPUT $combo
        incr t 10
    }
    sim_update_controls
    sim_redraw
    set ::sim_id [after 300 sim_step]
}

proc sim_stop {} {
    if {!$::sim_running} { return }
    if {$::sim_id ne ""} {
        catch {after cancel $::sim_id}
        set ::sim_id ""
    }
    set ::sim_running 0
    set ::status_text "Stopped"
    sim_log "Simulation STOPPED by user (press START to run again)." sys
    sim_update_controls
}

proc sim_clear {} {
    sim_reset_state
    set ::input_a 0
    set ::input_b 0
    .sim.log.t configure -state normal
    .sim.log.t delete 1.0 end
    .sim.log.t configure -state disabled
    sim_log "Cleared. Ready." sys
    sim_update_controls
    sim_redraw
}

proc sim_manual {} {
    if {$::sim_running} { return }
    if {$::gate_type eq "NOT"} { set ::input_b 0 }
    set ::out_value [evaluate_gate $::gate_type $::input_a $::input_b]
    if {$::gate_type eq "NOT"} {
        sim_log "MANUAL: A=$::input_a -> Y=$::out_value" sys
    } else {
        sim_log "MANUAL: A=$::input_a B=$::input_b -> Y=$::out_value" sys
    }
    sim_redraw
}

proc sim_gate_changed {} {
    sim_reset_state
    if {$::gate_type eq "NOT"} { set ::input_b 0 }
    sim_log "Gate changed to $::gate_type  ([sim_expression $::gate_type])" sys
    sim_update_controls
    sim_redraw
}

proc sim_update_controls {} {
    set run $::sim_running
    if {$run} { set s disabled } else { set s normal }
    foreach w {.sim.inputs.a.r0 .sim.inputs.a.r1} { $w configure -state $s }
    if {$run || $::gate_type eq "NOT"} { set sb disabled } else { set sb normal }
    foreach w {.sim.inputs.b.r0 .sim.inputs.b.r1} { $w configure -state $sb }
    if {$run} {
        .sim.gate.menu configure -state disabled
        .sim.buttons.start configure -state disabled
        .sim.buttons.stop configure -state normal
    } else {
        .sim.gate.menu configure -state readonly
        .sim.buttons.start configure -state normal
        .sim.buttons.stop configure -state disabled
    }
}

# ---------- drawing ----------------------------------------------------
proc sim_color {v} {
    if {$v eq "1"} { return #1e9e3a }
    return #999999
}

proc sim_draw_diagram {} {
    set c .sim.diagram
    $c delete all
    set g $::gate_type
    set a $::input_a
    set b $::input_b
    set y $::out_value
    set ca [sim_color $a]
    set cb [sim_color $b]
    set cy [sim_color $y]

    $c create rectangle 260 25 360 105 -fill #e8f0ff -outline #204080 -width 2
    $c create text 310 65 -text $g -font {Arial 16 bold} -fill #204080
    set outx 360
    if {$g eq "NOT" || $g eq "NAND" || $g eq "NOR" || $g eq "XNOR"} {
        $c create oval 360 59 372 71 -fill white -outline #204080 -width 2
        set outx 372
    }
    if {$g eq "NOT"} {
        $c create line 130 65 260 65 -width 4 -fill $ca
        $c create text 100 65 -text "A = $a" -font {Arial 12 bold} -fill $ca
    } else {
        $c create line 130 43 260 43 -width 4 -fill $ca
        $c create line 130 87 260 87 -width 4 -fill $cb
        $c create text 100 43 -text "A = $a" -font {Arial 12 bold} -fill $ca
        $c create text 100 87 -text "B = $b" -font {Arial 12 bold} -fill $cb
    }
    $c create line $outx 65 520 65 -width 4 -fill $cy
    $c create text 565 65 -text "Y = $y" -font {Arial 12 bold} -fill $cy
}

proc sim_trace_coords {pts left px high low} {
    set coords {}
    set prev ""
    foreach p $pts {
        lassign $p t v
        set x [expr {$left + $t * $px}]
        if {$v eq "1"} { set yy $high } else { set yy $low }
        if {$prev ne ""} { lappend coords $x $prev }
        lappend coords $x $yy
        set prev $yy
    }
    if {$prev ne ""} {
        set tn $::sim_time
        if {$tn > $::t_max} { set tn $::t_max }
        lappend coords [expr {$left + $tn * $px}] $prev
    }
    return $coords
}

proc sim_draw_wave {} {
    set c .sim.wave
    $c delete all
    set W 640
    set H 170
    set left 60
    set right 20
    set px [expr {double($W - $left - $right) / $::t_max}]
    set signals {{A a #1f5fbf} {B b #d07000} {Y y #1e9e3a}}
    if {$::gate_type eq "NOT"} { set signals {{A a #1f5fbf} {Y y #1e9e3a}} }
    set n [llength $signals]
    set rowh [expr {($H - 30) / $n}]

    for {set t 0} {$t <= $::t_max} {incr t 10} {
        set x [expr {$left + $t * $px}]
        $c create line $x 5 $x [expr {$H - 25}] -fill #dddddd -dash {2 2}
        $c create text $x [expr {$H - 12}] -text "$t ns" -font {Arial 8}
    }
    set i 0
    foreach sig $signals {
        lassign $sig label key color
        set top  [expr {5 + $i * $rowh}]
        set high [expr {$top + 10}]
        set low  [expr {$top + $rowh - 10}]
        $c create text 30 [expr {($high + $low) / 2}] -text $label -font {Arial 12 bold}
        $c create line $left $low [expr {$W - $right}] $low -fill #eeeeee
        set coords [sim_trace_coords $::wave($key) $left $px $high $low]
        if {[llength $coords] >= 4} {
            $c create line {*}$coords -width 3 -fill $color
        }
        incr i
    }
    set tn $::sim_time
    if {$tn > $::t_max} { set tn $::t_max }
    set cx [expr {$left + $tn * $px}]
    $c create line $cx 5 $cx [expr {$H - 25}] -fill red -dash {4 2}
}

proc sim_redraw {} {
    if {![winfo exists .sim]} { return }
    sim_draw_diagram
    sim_draw_wave
}

# ---------- VIEW RESULT window -----------------------------------------
proc sim_find_time {a b} {
    foreach row $::wave_data {
        lassign $row ra rb ry rt
        if {$ra == $a && $rb == $b} { return $rt }
    }
    return ""
}

proc sim_view_result {} {
    catch {destroy .result}
    toplevel .result
    set g $::gate_type
    wm title .result "Simulation Result - $g Gate"
    wm geometry .result +[expr {[winfo rootx .sim] + 80}]+[expr {[winfo rooty .sim] + 80}]

    label .result.title -text "$g Gate" -font {Arial 18 bold}
    label .result.expr  -text [sim_expression $g] -font {Arial 12}
    pack .result.title -pady {10 0}
    pack .result.expr

    frame .result.table
    pack .result.table -padx 20 -pady 10

    if {$g eq "NOT"} {
        set cols {A Output {Sim Time}}
    } else {
        set cols {A B Output {Sim Time}}
    }
    set ci 0
    foreach h $cols {
        label .result.table.h$ci -text $h -font {Arial 11 bold} -relief solid \
            -borderwidth 1 -width 14 -bg #d0d8e8
        grid .result.table.h$ci -row 0 -column $ci
        incr ci
    }

    set r 1
    foreach combo [sim_combos $g] {
        lassign $combo a b
        set y [evaluate_gate $g $a $b]
        set t [sim_find_time $a $b]
        if {$t eq ""} { set tt "not simulated" } else { set tt "$t ns" }
        if {$g eq "NOT"} { set vals [list $a $y $tt] } else { set vals [list $a $b $y $tt] }
        set outidx [expr {[llength $vals] - 2}]
        set ci 0
        foreach v $vals {
            set bg white
            if {$ci == $outidx} {
                if {$y == 1} { set bg #c8f7c5 } else { set bg #f7d4d4 }
            }
            label .result.table.c${r}_$ci -text $v -font {Arial 11} -relief solid \
                -borderwidth 1 -width 14 -bg $bg
            grid .result.table.c${r}_$ci -row $r -column $ci
            incr ci
        }
        incr r
    }

    set total [llength [sim_combos $g]]
    set done  [llength $::wave_data]
    if {$done > 0} {
        lassign [lindex $::wave_data end] a b y t
        if {$g eq "NOT"} { set inp "A=$a" } else { set inp "A=$a, B=$b" }
        label .result.final -text "FINAL OUTPUT = $y" -font {Arial 16 bold} \
            -fg [sim_color $y]
        label .result.detail -text "(last simulated input: $inp at $t ns)" -font {Arial 10}
        if {$done < $total} {
            label .result.state -text "Simulation incomplete: $done of $total combinations done." -fg #b00000
        } else {
            label .result.state -text "Simulation complete: all $total combinations done." -fg #1e7e34
        }
        pack .result.final .result.detail .result.state
    } else {
        label .result.final -text "No simulation results yet. Press START in the main window." \
            -font {Arial 11} -fg #b00000
        pack .result.final
    }
    button .result.close -text "Close" -width 12 -command {destroy .result}
    pack .result.close -pady 12
}

# ---------- build the main window --------------------------------------
toplevel .sim
wm title .sim "Event-Driven Digital Circuit Simulator and Execution Tracer"
wm resizable .sim 0 0
wm protocol .sim WM_DELETE_WINDOW {catch sim_stop; catch {destroy .result}; destroy .sim}

label .sim.title -text "Event-Driven Digital Circuit Simulator" -font {Arial 14 bold}

labelframe .sim.inputs -text "Inputs" -padx 8 -pady 4
frame .sim.inputs.a
label .sim.inputs.a.l -text "Input A:" -width 8 -anchor w
radiobutton .sim.inputs.a.r0 -text 0 -variable ::input_a -value 0 -command sim_manual
radiobutton .sim.inputs.a.r1 -text 1 -variable ::input_a -value 1 -command sim_manual
pack .sim.inputs.a.l .sim.inputs.a.r0 .sim.inputs.a.r1 -side left
frame .sim.inputs.b
label .sim.inputs.b.l -text "Input B:" -width 8 -anchor w
radiobutton .sim.inputs.b.r0 -text 0 -variable ::input_b -value 0 -command sim_manual
radiobutton .sim.inputs.b.r1 -text 1 -variable ::input_b -value 1 -command sim_manual
pack .sim.inputs.b.l .sim.inputs.b.r0 .sim.inputs.b.r1 -side left
pack .sim.inputs.a .sim.inputs.b -anchor w

labelframe .sim.gate -text "Logic Gate" -padx 8 -pady 8
ttk::combobox .sim.gate.menu -textvariable ::gate_type \
    -values {AND OR NOT NAND NOR XOR XNOR} -state readonly -width 10
pack .sim.gate.menu -pady 10
bind .sim.gate.menu <<ComboboxSelected>> sim_gate_changed

labelframe .sim.output -text "Output / Time" -padx 8 -pady 2
label .sim.output.val  -textvariable ::out_value -font {Arial 28 bold} -width 3
label .sim.output.time -textvariable ::time_text -font {Arial 11}
pack .sim.output.val .sim.output.time

canvas .sim.diagram -width 640 -height 130 -bg white -relief sunken -borderwidth 2
label  .sim.wlabel -text "Waveform / Timing Diagram" -anchor w
canvas .sim.wave -width 640 -height 170 -bg white -relief sunken -borderwidth 2
label  .sim.llabel -text "Event Log" -anchor w

frame .sim.log
text .sim.log.t -height 6 -width 85 -state disabled -font {Consolas 9} \
    -yscrollcommand {.sim.log.sb set}
scrollbar .sim.log.sb -command {.sim.log.t yview}
pack .sim.log.sb -side right -fill y
pack .sim.log.t -side left -fill both -expand 1
.sim.log.t tag configure in  -foreground #1f5fbf
.sim.log.t tag configure out -foreground #1e7e34
.sim.log.t tag configure sys -foreground #555555

frame .sim.buttons
button .sim.buttons.start -text START -width 12 -bg #c8f7c5 -command sim_start
button .sim.buttons.stop  -text STOP  -width 12 -bg #f7d4d4 -command sim_stop
button .sim.buttons.clear -text CLEAR -width 12 -bg #fff3c4 -command sim_clear
button .sim.buttons.view  -text "VIEW RESULT" -width 14 -bg #cfe3ff -command sim_view_result
pack .sim.buttons.start .sim.buttons.stop .sim.buttons.clear .sim.buttons.view \
    -side left -padx 6 -pady 6

label .sim.status -textvariable ::status_text -anchor w -relief sunken -borderwidth 1

grid .sim.title   -row 0 -column 0 -columnspan 3 -pady 6
grid .sim.inputs  -row 1 -column 0 -padx 6 -sticky nsew
grid .sim.gate    -row 1 -column 1 -padx 6 -sticky nsew
grid .sim.output  -row 1 -column 2 -padx 6 -sticky nsew
grid .sim.diagram -row 2 -column 0 -columnspan 3 -padx 6 -pady 4
grid .sim.wlabel  -row 3 -column 0 -columnspan 3 -padx 6 -sticky w
grid .sim.wave    -row 4 -column 0 -columnspan 3 -padx 6
grid .sim.llabel  -row 5 -column 0 -columnspan 3 -padx 6 -sticky w
grid .sim.log     -row 6 -column 0 -columnspan 3 -padx 6 -sticky ew
grid .sim.buttons -row 7 -column 0 -columnspan 3
grid .sim.status  -row 8 -column 0 -columnspan 3 -sticky ew -padx 6 -pady 4
grid columnconfigure .sim {0 1 2} -weight 1 -uniform cols

sim_log "Simulator ready. Choose a gate and press START." sys
sim_update_controls
sim_redraw
raise .sim
focus .sim
update
