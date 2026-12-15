#TODO Reformat in same style as everything else...

""" General function, use GCCOUNT, strict_feasibility::Bool
"""
function basic_performance(case::BESTCase; y0=0, plim=500)

    policies = case.policies
    data = case.data.testCaseData
    bess = case.bess
    PriceBounds = case.price.PriceBounds

    # Find data in tp format
    dataTP = combine(groupby(data, [:TradingDate, :TradingPeriod]), :DollarsPerMegawattHour => mean => :DollarsPerMegawattHour)

    # Initialize colours for different solver graphs
    colors = cgrad(:Blues, length(policies) + 1, categorical=true)

    # Initialize dataframe to print daily revenue results
    df_revenue = select(unique(case.data.testCaseData, :TradingDate), :TradingDate)
    Revenues = Dict(
        policy => Vector{Float64}(undef, nrow(df_revenue))
        for policy in keys(case.policies)
    )

    # focusDays = [Date("2025-03-24"), Date("2024-01-05")]

    # create individual visual for each day
    for (dayIdx, day) in enumerate(groupby(dataTP, :TradingDate))

        # day.TradingDate[1] in focusDays || continue

        # Initialize plot
        p = plot(xlabel="time of day (HH)", ylabel="Battery charge (MWh)", legend=:topright)

        # format x-axis
        vals = range(0, 24, length=nrow(day)+1)
        ticks = 0:0.5:24
        labels = [mod(x, 1) == 0 ? string(Int(x)) : "" for x in ticks]

        # Plot each all solvers on same canvas
        for (solverIdx, (solver, policy))  in enumerate(case.policies)

            # logic for gate closure or not
            if ndims(policy.BellmanVals) == 3 
                hasGC = false
            elseif ndims(policy.BellmanVals) == 4 
                hasGC = true
            else
                error("Unexpected dimensions")
            end

            # Set initial conditions
            dailyRevenue = 0
            yHistory = [y0]
            i = find_band(first(day.DollarsPerMegawattHour), case.price.PriceBounds[:,case.TP])  # assume price of yesterday TP48 is same as today TP1
            if hasGC
                u0 = policy.tradeDecisions[case.TP, y0+1, case.stacks.idleStackIdx, i, :]
                uIdx = case.stacks.stackToIdx[Tuple(u0)]
            end

            # Follow decisions stage by stage
            for (stage, interval) in enumerate(eachrow(day))
                
                # Variables
                yIn = yHistory[end]
                j = find_band(interval.DollarsPerMegawattHour, case.price.PriceBounds[:,stage])

                # Update storage
                if hasGC

                    yNext = yIn - case.stacks[uIdx][j]
                    if yNext < 0 || yNext > case.bess.storageCapacityMWh
                        error("yNext=$yNext outside range for t=$stage")
                    end
                    uNext = policy.tradeDecisions[stage, yIn+1, uIdx, j, :] # TODO: sotrage should be uIn or uNext???!!!
                    uIdx = case.stacks.stackToIdx[Tuple(uNext)]

                else
                    yNext = policy.storageDecisions[stage, yIn+1, i, j]
                end
                push!(yHistory, yNext)

                # Update revenue
                dailyRevenue += interval.DollarsPerMegawattHour*(yIn - yNext)

                i = j
            end

            # Plot storage on left axis
            plot!(p, vals, yHistory,
                title="$(day.TradingDate[1])",
                ylims=(-0.03*bess.storageCapacityMWh,1.03*bess.storageCapacityMWh),
                label=String(solver),
                color=colors[solverIdx+1],
                linewidth=2,
                ytickfontcolor=:blue,
                y_guidefontcolor=:blue,
                xticks=(ticks, labels)
            )

            # save revenue
            Revenues[Symbol(solver)][dayIdx] = dailyRevenue*200/case.bess.storageCapacityMWh
            #                                              ^ this adjust revenue to 200MWh battery... TODO: THIS SHOULD NOT BE HARDCODED!

        end

        # plot price on right axis
        p2 = twinx(p)
        plot!(p2, vals[1:end-1], day.DollarsPerMegawattHour,
        ylabel="Price (\$/MWh)", 
        legend=false, 
        color=:red,
        linestyle=:solid,
        linewidth=2, 
        ytickfontcolor=:red,
        y_guidefontcolor=:red,
        xticks=:none) # Hides overlapping x-ticks from the second axis

        # format right y-axis
        pmax = maximum(day.DollarsPerMegawattHour)
        if plim < pmax
            ylims!(p2, (-0.03*pmax, 1.03*pmax))
            annotate!(p2, [(12, pmax/2, text("ADJUSTED PRICE SCALE"))])
        else
            ylims!(p2, (-0.03*plim,1.03*plim))
        end

        display(p)
        # savefig(p, "plots/ResultsDay$(dayIdx).pdf")
    end

    # Show revenue table
    insertcols!(df_revenue, Revenues...)
    show(df_revenue, allrows=true)
    println("")
    println("GC has higher revenue for $(count(df_revenue._BEST_now .< df_revenue._BEST_gc)) of the days in the set")
end


function policy_breakdown(case::BESTCase)
    
    C = case.bess.chargeCapacityInterval
    D = case.bess.dischargeCapacityInterval
    E = case.bess.storageCapacityMWh

    for (name, policy) in case.policies

        if ndims(policy.BellmanVals) == 3 
            hasGC = false
        elseif ndims(policy.BellmanVals) == 4 
            hasGC = true
        else
            error("Unexpected dimensions")
        end

        V = policy.BellmanVals;
        u = policy.tradeDecisions
        y = policy.storageDecisions

        println("POLICY = $name")

        total = 0
        idle = 0
        cCap = 0
        dCap = 0
        eCap = 0
        zCap = 0
        lcCap = 0
        ldCap = 0
        idk = 0

        # idleATeCap = 0

        if hasGC
            for t in 1:case.T
                println("scanning t=$t")
                for e in 0:case.bess.storageCapacityMWh
                    for uIdx in 1:1001
                        for i in 1:case.PBANDS
                            V[t,e+1,uIdx,i] < 0 && continue
                            for j in 1:case.PBANDS
                                total += 1

                                Uhere = u[t,e+1,uIdx,i,j]
                                Yhere = y[t,e+1,uIdx,i,j]
                                
                                if Uhere == 0
                                    idle += 1
                                    # if Yhere == 0
                                    #     idleATeCap += 1
                                    # end
                                elseif Uhere == -C
                                    cCap += 1
                                elseif Uhere == D
                                    dCap += 1
                                elseif Yhere == E
                                    eCap += 1
                                elseif Yhere == 0
                                    zCap += 1
                                elseif -C < Uhere < 0
                                    lcCap += 1
                                elseif 0 < Uhere < D
                                    ldCap += 1
                                else
                                    print("this means something went wrong...")
                                    idk += 1
                                end
                            end
                        end
                    end
                end
            end
        else
            for t in 1:case.T
                for e in 0:case.bess.storageCapacityMWh
                    for i in 1:case.PBANDS
                        for j in 1:case.PBANDS
                            total += 1
                            
                            Uhere = u[t,e+1,i,j]
                            Yhere = y[t,e+1,i,j]
                            
                            if Uhere == 0
                                idle += 1
                                # if Yhere == 0
                                #     idleATeCap += 1
                                # end
                            elseif Uhere == -C
                                cCap += 1
                            elseif Uhere == D
                                dCap += 1
                            elseif Yhere == E
                                eCap += 1
                            elseif Yhere == 0
                                zCap += 1
                            elseif -C < Uhere < 0
                                lcCap += 1
                            elseif 0 < Uhere < D
                                ldCap += 1
                            else
                                print("this means something went wrong...")
                                idk += 1
                            end
                        end
                    end
                end
            end
        end

        @show(idle/total)
        @show(cCap/total)
        @show(dCap/total)
        @show(eCap/total)
        @show(zCap/total)
        @show(lcCap/total)
        @show(ldCap/total)
    end 
        

end

function historic_performance_noGC(case::BESTCase; y0=0, plim=500)

    policies = case.policies
    data = case.data.testCaseData
    bess = case.bess
    PriceBounds = case.price.PriceBounds

    # Initialize colours for different solver graphs
    colors = cgrad(:Blues, length(policies) + 1, categorical=true)

    # Initialize dataframe to print daily revenue results
    df_revenue = select(unique(case.data.testCaseData, :TradingDate), :TradingDate)
    Revenues = Dict(
        policy => Vector{Float64}(undef, nrow(df_revenue))
        for policy in keys(case.policies)
    )

    # create individual visual for each day
    for (dayIdx, day) in enumerate(groupby(data, :TradingDate))

        # Initialize plot
        p = plot(xlabel="time of day (HH)", ylabel="Battery charge (MWh)", legend=:topleft)

        # format x-axis
        vals = range(0, 24, length=nrow(day)+1)
        ticks = 0:0.5:24
        labels = [mod(x, 1) == 0 ? string(Int(x)) : "" for x in ticks]

        # Plot each all solvers on same canvas
        for (solverIdx, (solver, policy))  in enumerate(case.policies)

            # Set initial conditions
            dailyRevenue = 0
            yHistory = [y0]

            # Follow decisions stage by stage
            for (stage, interval) in enumerate(eachrow(day))

                # Variables
                yIn = yHistory[stage]
                i = find_band(interval.DollarsPerMegawattHour, PriceBounds[:,interval.TradingPeriod])

                # Update storage
                yNext = policy.storageDecisions[stage, yIn+1, i]
                push!(yHistory, yNext)

                # Upddate revenue
                dailyRevenue += interval.DollarsPerMegawattHour*(yIn - yNext)
            end

            # Plot storage on left axis
            plot!(p, vals, yHistory,
                title="$(day.TradingDate[1])",
                ylims=(-0.03*bess.storageCapacityMWh,1.03*bess.storageCapacityMWh),
                label=String(solver),
                color=colors[solverIdx+1],
                linewidth=2,
                ytickfontcolor=:blue,
                y_guidefontcolor=:blue,
                xticks=(ticks, labels)
            )

            # save revenue
            Revenues[Symbol(solver)][dayIdx] = dailyRevenue
        end

        # plot price on right axis
        p2 = twinx(p)
        plot!(p2, vals[1:end-1], day.DollarsPerMegawattHour,
        ylabel="Price (\$/MWh)", 
        legend=false, 
        color=:red,
        linestyle=:solid,
        linewidth=2, 
        ytickfontcolor=:red,
        y_guidefontcolor=:red,
        xticks=:none) # Hides overlapping x-ticks from the second axis

        # format right y-axis
        pmax = maximum(day.DollarsPerMegawattHour)
        if plim < pmax
            ylims!(p2, (-0.03*pmax, 1.03*pmax))
            annotate!(p2, [(12, pmax/2, text("ADJUSTED PRICE SCALE"))])
        else
            ylims!(p2, (-0.03*plim,1.03*plim))
        end

        display(p)
    end

    # Show revenue table
    insertcols!(df_revenue, Revenues...)
    display(df_revenue) 
end


function OLDhistoric_performance_1hr(case::BESTCase; f=conservative, y0=zeros(Int, 12), U=zeros(Int, 12 - 1, 10), plim=500)

    policies = case.policies
    data = case.data.testCaseData
    bess = case.bess
    PriceBounds = case.price.PriceBounds

    colors = cgrad(:Blues, length(policies) + 1, categorical=true)

    # create individual visual for each day
    for day in groupby(data, :TradingDate)

        # Initialize plot
        p = plot(xlabel="time of day (HH)", ylabel="Battery charge (MWh)", legend=:topleft)

        # format x-axis
        vals = range(0, 24, length=nrow(day)+1)
        ticks = 0:0.5:24
        labels = [mod(x, 1) == 0 ? string(Int(x)) : "" for x in ticks]

        # Plot each all solvers on same canvas
        for (idx, (solver, policy))  in enumerate(case.policies)

            # Set initial conditions
            dailyRevenue = 0
            yHistory = [yi for yi in y0]

            # Follow decisions stage by stage
            for (stage, interval) in enumerate(eachrow(day))

                # Variables
                yIn = f(case, yHistory[stage], U)
                i = find_band(interval.DollarsPerMegawattHour, PriceBounds[:,interval.TradingPeriod])

                if yIn < 0  
                    # @warn "infeasible f(⋅)"
                    yIn = 0
                elseif yIn > case.bess.storageCapacityMWh
                    # @warn "infeasible f(⋅)"
                    yIn = case.bess.storageCapacityMWh
                end
                # Update storage
                yNext = policy.storageDecisions[stage, yIn+1, i]
                push!(yHistory, yNext)

                # Upddate revenue
                dailyRevenue += interval.DollarsPerMegawattHour*(yIn - yNext)

                # Update unrealised trades
                uNext = vec(policy.tradeDecisions[stage, yIn+1, :])
                # println("$stage: $yNext")
                U = [U[2:end, :]; uNext']
            end

            # Plot storage on left axis
            plot!(p, vals, yHistory[12:end],
                title="$(day.TradingDate[1]); revenue=\$$(round(dailyRevenue, digits=2))",
                ylims=(-0.03*bess.storageCapacityMWh,1.03*bess.storageCapacityMWh),
                label=String(solver),
                color=colors[idx+1],
                linewidth=2,
                ytickfontcolor=:blue,
                y_guidefontcolor=:blue,
                xticks=(ticks, labels)
            )
        end

        # plot price on right axis
        p2 = twinx(p)
        plot!(p2, vals[1:end-1], day.DollarsPerMegawattHour,
        ylabel="Price (\$/MWh)", 
        legend=false, 
        color=:red,
        linestyle=:solid,
        linewidth=2, 
        ytickfontcolor=:red,
        y_guidefontcolor=:red,
        xticks=:none) # Hides overlapping x-ticks from the second axis

        # format right y-axis
        pmax = maximum(day.DollarsPerMegawattHour)
        if plim < pmax
            ylims!(p2, (-0.03*pmax, 1.03*pmax))
            annotate!(p2, [(12, pmax/2, text("ADJUSTED PRICE SCALE"))])
        else
            ylims!(p2, (-0.03*plim,1.03*plim))
        end

        display(p)
    end
end


function historic_performance_1hGC(case::BESTCase; f=conservative, y0=0, plim=500)

    GCCOUNT = case.GCCOUNT
    PBANDS = case.PBANDS
    policies = case.policies
    data = case.data.testCaseData
    bess = case.bess
    PriceBounds = case.price.PriceBounds

    # Initialize colours for different solver graphs
    colors = cgrad(:Blues, length(policies) + 1, categorical=true)

    # Initialize dataframe to print daily revenue results
    df_revenue = select(unique(case.data.testCaseData, :TradingDate), :TradingDate)
    Revenues = Dict(
        policy => Vector{Float64}(undef, nrow(df_revenue))
        for policy in keys(case.policies)
    )

    # create individual visual for each day
    for (dayIdx, day) in enumerate(groupby(data, :TradingDate))

        # Initialize plot
        p = plot(xlabel="time of day (HH)", ylabel="Battery charge (MWh)", legend=:topleft)

        # format x-axis
        vals = range(0, 24, length=nrow(day)+1)
        ticks = 0:0.5:24
        labels = [mod(x, 1) == 0 ? string(Int(x)) : "" for x in ticks]

        # Plot each all solvers on same canvas
        for (solverIdx, (solver, policy))  in enumerate(case.policies)

            # Set initial conditions
            yIn = y0
            dailyRevenue = 0
            yHistory = fill(y0, GCCOUNT)  # all 'yesterday' storage levels are y0
            UHistory = policy.tradeDecisions[1:GCCOUNT, y0+1, :]  # 'yesterday' optimal decisions
            yEstim = [] 

            # Follow decisions stage by stage
            for (stage, interval) in enumerate(eachrow(day))
                println(stage)
                # Observe real-time dispatch

                # observe market price
                i = find_band(interval.DollarsPerMegawattHour, PriceBounds[:,interval.TradingPeriod])

                # dispatch
                yNext = yIn + UHistory[stage+GCCOUNT-1, i]
                if stage == 192
                    @show(yNext)
                    @show(yHistory)
                    @show(yEstim)
                    @show(UHistory[stage+GCCOUNT-1, i])
                end
                yNext = feasible_storage(case, yNext, strict_feasibility=true)
                push!(yHistory, yNext)

                # Upddate revenue
                dailyRevenue += interval.DollarsPerMegawattHour*(yIn - yNext)
                yIn = yNext

                # Submit optimal future trade at GC


                # Estimate incoming storage
                yCandidate = f(case, yHistory[stage], UHistory[stage:stage+GCCOUNT-1, :])  # TODO: CANT JUST GRAB y FROM JUST BEFORE! NEEDS TO BE FROM GC!
                
                # if stage == 99
                #     @show(yCandidate)
                #     @show(yHistory)
                #     @show(yEstim)
                #     @show(UHistory[stage:stage+GCCOUNT-1, :])
                # end
                yCandidate = feasible_storage(case, yCandidate, strict_feasibility=true)
                push!(yEstim, yCandidate)

                # submit optimal trade
                uStar = policy.tradeDecisions[stage, yCandidate+1, :]
                UHistory = [UHistory; uStar']
            end

            # Plot storage on left axis
            plot!(p, vals, yHistory[GCCOUNT:end],
                title="$(day.TradingDate[1])",
                ylims=(-0.03*bess.storageCapacityMWh,1.03*bess.storageCapacityMWh),
                label=String(solver),
                color=colors[solverIdx+1],
                linewidth=2,
                ytickfontcolor=:blue,
                y_guidefontcolor=:blue,
                xticks=(ticks, labels)
            )

            # save revenue
            Revenues[Symbol(solver)][dayIdx] = dailyRevenue
        end

        # plot price on right axis
        p2 = twinx(p)
        plot!(p2, vals[1:end-1], day.DollarsPerMegawattHour,
        ylabel="Price (\$/MWh)", 
        legend=false, 
        color=:red,
        linestyle=:solid,
        linewidth=2, 
        ytickfontcolor=:red,
        y_guidefontcolor=:red,
        xticks=:none) # Hides overlapping x-ticks from the second axis

        # format right y-axis
        pmax = maximum(day.DollarsPerMegawattHour)
        if plim < pmax
            ylims!(p2, (-0.03*pmax, 1.03*pmax))
            annotate!(p2, [(12, pmax/2, text("ADJUSTED PRICE SCALE"))])
        else
            ylims!(p2, (-0.03*plim,1.03*plim))
        end

        display(p)
    end

    # Show revenue table
    insertcols!(df_revenue, Revenues...)
    display(df_revenue) 
end




#TODO: performance with simulated data?






function bellman_visual_check_grid(case::BESTCase, policy::String, xdim::Int, seriesdim::Int, subplotdim::Int; highlight_peaks::Bool=true, plot_derivatives::Bool=false, save_image::Bool=false)
    # Dimension convention
    # 1 = time
    # 2 = storage
    # 3 = price

    # Reject incorrect dim inputs
    if Set((xdim, seriesdim, subplotdim)) != Set((1, 2, 3))
        throw(ArgumentError("Inputs must be a permutation of 1, 2, and 3 with no repetition."))
    end

    # Get BellmanVals
    V = case.policies[Symbol(policy)].BellmanVals

                
    # Plot derivative dVdxdim instead
    if plot_derivatives
        V=diff(V, dims=xdim)
    end

    # Set all axes limits
    global_ylims = (
        minimum(V),
        maximum(V)
    )

    # Dimension
    dim_names = ["t", "y", "π"]

    # Get representative values for longer sets
    dim_vals = [
        # round.(Int, range(1, case.T, length=case.PBANDS)),
        collect(1:30:case.T),
        round.(Int, range(0, case.bess.storageCapacityMWh, length=case.PBANDS)),
        collect(1:case.PBANDS)
    ]

    peak_times = Dict(
        91  => (label = "Morning Peak", color = colorant"gold"),
        211 => (label = "Evening Peak", color = colorant"dodgerblue"),
    )

    # Set color gradient
    colors = cgrad([:red, :green], case.PBANDS, categorical=true)
    get_series_color(seriesval, j) = highlight_peaks && seriesdim == 1 && haskey(peak_times, seriesval) ?
        peak_times[seriesval].color :
        colors[j]

    # Get vals
    xvals       = dim_vals[xdim]
    seriesvals  = dim_vals[seriesdim]
    subplotvals = dim_vals[subplotdim]

    # Figure layout
    l = @layout [
        ylab{0.002w} grid(2,5) leg{0.05w}
        _ xlab{0.002h} _
    ]

    # define plot
    p = plot(layout=l, size=(1850,700))

    # Empty left panel to fit y-axis titles
    plot!(p[1], framestyle=:none, ticks=nothing)

    # plot V
    for (i, subplotval) in enumerate(subplotvals)

        # Logic for whether to display axes ticks and titles 
        show_x = (i - 1) ÷ 5 == 1
        show_y = (i - 1) % 5 == 0

        # Append peak label to subplot title if subplot is t
        subplot_title = "$(dim_names[subplotdim]) = $subplotval"
        if highlight_peaks && subplotdim == 1 && haskey(peak_times, subplotval)
            subplot_title *= " ($(peak_times[subplotval].label))"
        end

        # Format subplot i
        plot!(
            p[i+1],
            title = subplot_title,
            xlabel = show_x ? dim_names[xdim] : "",
            ylabel = show_y ? "V" : "",
            xformatter = show_x ? identity : _ -> "",
            yformatter = show_y ? identity : _ -> "",
            legend = false,
        )

        # plot V for suplot i
        for (j, seriesval) in enumerate(seriesvals)
            
            # Draw series in peak colour if series is t
            line_color = get_series_color(seriesval, j)

            # Format V for subplot and series
            inds = Any[Colon(), Colon(), Colon()]
            storage_shift(dim, val) = dim == 2 ? val + 1 : val
            inds[seriesdim]  = storage_shift(seriesdim,  seriesval)
            inds[subplotdim] = storage_shift(subplotdim, subplotval)
            y = vec(V[inds...])

            # draw series
            plot!(
                p[i+1],
                y,
                color = line_color,
                label = false,
                ylims=global_ylims,
            )

            # Draw verctical lines at peak times if x axis is time
            if highlight_peaks && xdim == 1
                for (t_peak, (_, peak_color)) in peak_times
                    vline!(
                        p[i+1],
                        [t_peak],
                        color = peak_color,
                        linewidth = 1,
                        linestyle = :dash,
                        label = false,
                        linealpha = 0.2,
                    )
                end
            end
        end
    end

    # Legend panel

    # Draw fake series for legend to recognise
    for (j, seriesval) in enumerate(seriesvals)
        # Draw series in peak colour if series is t
        line_color = get_series_color(seriesval, j)
        
        plot!(
            p[12],
            [NaN],
            [NaN],
            color = line_color,
            label = string(seriesval),
        )
    end

    # display legend
    plot!(
        p[12],
        framestyle = :none,
        grid = false,
        legend = :left,
        legend_title = dim_names[seriesdim],
        ticks = nothing,
    )

    # Empty left panel to fit x-axis titles
    plot!(p[13], framestyle=:none, ticks=nothing)

    # return complete plot
    if save_image
        filename = "plots/" * policy * "_" * dim_names[xdim] * "_" * dim_names[seriesdim] * "_" * dim_names[subplotdim] * ".pdf"
        savefig(p, filename)
    else
        display(p)
    end
end


function bellman_visual_check_gif( case::BESTCase, policy::String, xdim::Int, seriesdim::Int, animdim::Int)

    # Dimension convention
    # 1 = time
    # 2 = storage
    # 3 = price

    if Set((xdim, seriesdim, animdim)) != Set((1,2,3))
        throw(ArgumentError("Inputs must be a permutation of 1, 2, and 3."))
    end

    @warn "bellman_visual_check_gif() can take a few minutes to run."

    V = case.policies[Symbol(policy)].BellmanVals

    global_ylims = (
        minimum(V),
        maximum(V)
    )

    dim_names = ["t", "y", "π"]

    # Full dimensions for animation
    full_vals = [
        collect(1:case.T),
        collect(0:case.bess.storageCapacityMWh),
        collect(1:case.PBANDS)
    ]

    # Representative values for series only
    rep_vals = [
        round.(Int, range(1, case.T, length=10)),
        round.(Int, range(0, case.bess.storageCapacityMWh, length=10)),
        collect(1:case.PBANDS)
    ]

    xvals      = full_vals[xdim]
    animvals   = full_vals[animdim]
    seriesvals = rep_vals[seriesdim]

    colors = cgrad( [:red, :green], length(seriesvals), categorical=true)

    anim = @animate for animval in animvals

        println("$animval")

        p = plot(
            xlabel = dim_names[xdim],
            ylabel = "V",
            title = "$(dim_names[animdim]) = $animval",
            legend = :outerright,
            legend_title = dim_names[seriesdim],
            ylims = global_ylims,
        )

        for (j, seriesval) in enumerate(seriesvals)

            inds = Any[Colon(), Colon(), Colon()]
            storage_shift(dim, val) = dim == 2 ? val + 1 : val
            inds[seriesdim]  = storage_shift(seriesdim, seriesval)
            inds[animdim] = storage_shift(animdim, animvals)
            y = vec(V[inds...])

            plot!(
                p,
                y,
                color = colors[j],
                label = string(seriesval),
            )
        end
    end

    gif(anim, "output.gif", fps=20)
end