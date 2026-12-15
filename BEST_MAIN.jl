# # # # # # # # # # #
 # # #PACKAGES # # # 
# # # # # # # # # # #

using JuMP
import HiGHS
using DataFrames
using CSV
using StatsBase
using Dates 
using TimeZones
using Random
using Distributions
using Serialization
using Plots


# # # # # # # # # # #
 # #SUBDIRECTORIES # 
# # # # # # # # # # #

mkpath("Plots")
mkpath("Serials/NodeData")
mkpath("Serials/PriceProcess")
#TODO: CHECK DispatchEnergyPrices DIRECTORY EXISTS IN CORRECT FORMAT!


# # # # # # # # # # #
 # # # MODULES # # # 
# # # # # # # # # # #

include("BEST_helper_functions.jl")
include("BEST_data_managers.jl")
include("BEST_price_models.jl")
include("BEST_static_policy_optimizers.jl")
include("BEST_performance_tests.jl")


# # # # # # # # # # #
 # # # TOGGLES # # # 
# # # # # # # # # # #

clearNodeData = false


# # # # # # # # # # #
 # # #PARAMETERS # # 
# # # # # # # # # # #

TP = 48  # number of trading periods in a day
PERPERIOD = 1  # number of trading intervals per trading period (i.e.: 6x 5-min in a 30-min tp)
GCCOUNT = 0  # number of trading intervals between Gate Closure and real time (i.e.: 12x 5-min in a 1-hr GC)
PBANDS = 10  # number of price bands
node = "OTA2201"  # Prices from this GIP/GXP
storageCapacityMWh = 8  # BESS Energy Capacity (MWh)
dischargeCapacityMW = 4  # BESS discharge power capacity (MW)
chargeCapacityMW = 4  # BESS charge power capacity (MW)


# # # # # # # # # # #
 # # # PROBLEM # # # 
# # # # # # # # # # #

# Defire problem case
case = BESTCase(TP, PERPERIOD, GCCOUNT, PBANDS)

# Handle data
set_data!(case, node, clearNodeData)
# set_data!(case, node, clearNodeData, include_partial_clean_data=false)

# Define price process
set_price!(case, first_order_markov_price_process)

# Define BESS
set_BESS!(case, storageCapacityMWh, dischargeCapacityMW, chargeCapacityMW)

# Optimize
@time solve_policy!(case, _BEST_now)
@time solve_policy!(case, _BEST_gc)
# solve_policy!(case, _BEST_legacy)
# solve_policy!(case, _BEST_monotonic)
# solve_policy!(case, [_BEST_legacy, _BEST_monotonic])


# Plots
basic_performance(case)
policy_breakdown(case)
# historic_performance_1hGC(case)  # TODO THIS DOES NOT WORK!

# error("STOP HERE")

# bellman_visual_check_grid(case, "_BEST_monotonic", 1, 2, 3)
# bellman_visual_check_grid(case, "_BEST_monotonic", 1, 3, 2)
# bellman_visual_check_grid(case, "_BEST_monotonic", 2, 1, 3)
# bellman_visual_check_grid(case, "_BEST_monotonic", 3, 1, 2)
# bellman_visual_check_grid(case, "_BEST_monotonic", 2, 3, 1)
# bellman_visual_check_grid(case, "_BEST_monotonic", 3, 2, 1)

# bellman_visual_check_gif(case, "_BEST_legacy", 2, 3, 1)

# V=case.policies[:_BEST_now].BellmanVals;
# u=case.policies[:_BEST_now].tradeDecisions;
# y=case.policies[:_BEST_now].storageDecisions;

# C = case.bess.chargeCapacityInterval
# D = case.bess.dischargeCapacityInterval
# E = case.bess.storageCapacityMWh

# total = 0
# idle = 0
# cCap = 0
# dCap = 0
# eCap = 0
# zCap = 0
# lcCap = 0
# ldCap = 0
# idk = 0

# idleATeCap = 0

# for t in 1:case.T
#     println("solving t=$t")
#     for e in 0:case.bess.storageCapacityMWh
#         # for uIdx in 1:1001
#             for i in 1:case.PBANDS
#                 # V[t,e+1,uIdx,i] < 0 && continue
#                 for j in 1:case.PBANDS
#                     total += 1

#                     # no gc
#                     Uhere = u[t,e+1,i,j]
#                     Yhere = y[t,e+1,i,j]

#                     # # with gc
#                     # Uhere = u[t,e+1,uIdx,i,j]
#                     # Yhere = y[t,e+1,uIdx,i,j]
                    
#                     if Uhere == 0
#                         idle += 1
#                         if Yhere == 0
#                             idleATeCap += 1
#                         end
#                     elseif Uhere == -C
#                         cCap += 1
#                     elseif Uhere == D
#                         dCap += 1
#                     elseif Yhere == E
#                         eCap += 1
#                     elseif Yhere == 0
#                         zCap += 1
#                     elseif -C < Uhere < 0
#                         lcCap += 1
#                     elseif 0 < Uhere < D
#                         ldCap += 1
#                     else
#                         print("this means something went wrong...")
#                         idk += 1
#                     end
#                 end
#             end
#         # end
#     end
# end

# @show(idle/total)
# @show(cCap/total)
# @show(dCap/total)
# @show(eCap/total)
# @show(zCap/total)
# @show(lcCap/total)
# @show(ldCap/total)




# println("all unique: $(length(u))")
# println("capacity C: $(count(x->x==-2,u))")
# println("capacity D: $(count(x->x==2,u))")
# println("capacity E: $(count(x->x==8,y[:,8,:,:]))")
# println("capacity 0: $(count(x->x==0,y[:,2,:,:]))")
# println("choose idle: $(count(x->x==0,u))")
# # error("STOP HERE!")
# println("choose <C: $(count(x->x==-1,u[:,1:7,:,:]))")
# println("choose <D: $(count(x->x==1,u[:,3:9,:,:]))")

# println("")
# println("most common non CDE0")
# for val = 1:4
#     println("choose +-$val: $(count(x->x==-val,u[:,1:16,:,:]) + (count(x->x==val,u[:,6:end,:,:])))")
#     h1=histogram(getindex.(findall(x->x==val,u[:,6:end,:,:]), 2).+4, bins = -0.5:21.5, label="u=$val", xlabel="y", ylabel="freq")
#     display(h1)
#     h2=histogram(getindex.(findall(x->x==-val,u[:,1:16,:,:]), 2).-1, bins = -0.5:21.5, label="u=$(-val)", xlabel="y", ylabel="freq")
#     display(h2)
# end

# temp = findall(x->x==1,u[:,6:end,:,:])
# histogram(getindex.(temp, 1), bins = 0:48)

# println("")
# println("full stacks")

# println("all stacks: $(length(u[:,:,:,1]))")
# println("all trades in stack are capacity C or D: $(count(vec -> all(x -> abs(x) == 5, vec), eachslice(u, dims=(1, 2, 3))))")
# println("all trades in stack are capacity C or D or idle: $(count(vec -> all(x -> abs(x) == 5 || x==0, vec), eachslice(u, dims=(1, 2, 3))))")


# # @show(CD)
# # @show(CDidle)
# # @show(CDE0)
# # @show(CDE0idle)

# # @show(length(u))
# # @show(count(x->x==5,u))
# # @show(count(x->x==-5,u))
# # @show(count(x->x==0,u))
# # @show(count(x->1<=x<=4,u))
# # @show(count(x->-4<=x<=-1,u))


# # @show(count(x->x==0,y[:,2:5,:,:]))
# # @show(count(x->x==20,y[:,17:20,:,:]))


# # @show(count(x->1<=x<=4,u[:,6:end,:,:]))
# # @show(count(x->-4<=x<=-1,u[:,1:16,:,:]))




# # REALLY OLD FROM HERE ON


# # # WORKSPACE



# # PRICE TRANSITIONS OVER MULTIPLE PERIODS
# T = case.price.TransitionMatrix[:,:,36]
# S = case.price.TransitionMatrix[:,:,36]

# hm=heatmap(S, clim=(0.0,1.0))
# display(hm)
# for i in 1:12
#     S = S*T
#     hm=heatmap(S, clim=(0.0,1.0))
#     display(hm)
# end




# tallies = sum(case.price.TransitionTally, dims=2)[:,1,:]
# plot(tallies)

# least_common_band = [a[1] for a in argmin(tallies, dims=1)]
# # check how far from average/outliers...?




#investigate bellman values

# V = case.policies[:_BEST_monotonic].BellmanVals

# # y-SERIES
# colors = cgrad([:red, :green], case.bess.storageCapacityMWh÷20+1, categorical=true)
 
# for t in 1:case.T+1
#     p=plot()
#     for e in 0:20:case.bess.storageCapacityMWh
#         plot!(p, V[t,e+1,:], title="t=$t", xlabel="π", ylabel="V_t(y,π)", legend_title = "y", label=string(e), color = colors[e÷20+1], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end

# for i in 1:PBANDS
#     p=plot()
#     for e in 0:20:case.bess.storageCapacityMWh
#         plot!(p, V[:,e+1,i], title="π=$i", xlabel="t", ylabel="V_t(y,π)", legend_title = "y", label=string(e), color = colors[e÷20+1], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end


# # π-SERIES
# colors = cgrad([:red, :green], PBANDS, categorical=true)

# for e in 0:case.bess.storageCapacityMWh
#     p=plot()
#     for i in 1:PBANDS
#         plot!(p, V[:,e+1,i], title="y=$e", xlabel="t", ylabel="V_t(y,π)", legend_title = "π", label=string(i), color = colors[i], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end

# # anim = @animate 
# for t in 1:case.T+1
#     p=plot()
#     for i in 1:PBANDS
#         plot!(p, V[t,:,i], title="t=$t", xlabel="y", ylabel="V_t(y,π)", legend_title = "π", label=string(i), color = colors[i], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end
# # mp4(anim, "Enveloppe.mp4", fps=20)

# # NOTE: Devrivatives
# # for t in 1:case.T+1
# #     p=plot()
# #     for i in 1:PBANDS
# #         dVdy = diff(V[t,:,i])
# #         plot!(p, dVdy, title="t=$t", xlabel="y", ylabel="∂V_t(y,π)/∂y", legend_title = "π", label=string(i), color = colors[i], legend=:outerright, ylims=(0,700))
# #     end
# #     display(p)
# # end


# # t-SERIES
# colors = cgrad([:red, :green], case.T÷12+1, categorical=true)

# for i in 1:PBANDS
#     p=plot()
#     for t in 1:12:case.T+1
#         plot!(p, V[t,:,i], title="π=$i", xlabel="e", ylabel="V_t(y,π)", legend_title = "t", label=string(t), color = colors[t÷12+1], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end

# for e in 0:case.bess.storageCapacityMWh
#     p=plot()
#     for t in 1:12:case.T+1
#         plot!(p, V[t,e+1,:], title="y=$e", xlabel="π", ylabel="V_t(y,π)", legend_title = "t", label=string(t), color = colors[t÷12+1], legend=:outerright, ylims=(0,1.5*10^5))
#     end
#     display(p)
# end




# monotonicADR = Matrix{Bool}(undef, case.T, case.bess.storageCapacityMWh+1)

# for t in 1:case.T
#     for e in 1:case.bess.storageCapacityMWh+1
#         slice = vec(case.policies[:_BEST_monotonic].BellmanVals[t, e, :])
        
#         monotonicADR[t, e] = issorted(slice, rev=true)
#     end
# end

# hm = heatmap(Int.(monotonicADR'), c = [:red, :green], 
#     legend = false, 
#     aspect_ratio = :equal, 
#     xlabel="5-min period", 
#     ylabel="State of Charge (MWh)", 
#     xlim=(1,case.T), 
#     ylim=(1,case.bess.storageCapacityMWh+1),
#     size=(528,448)
# )


# monotonicP = Matrix{Bool}(undef, case.T, case.PBANDS)

# for t in 1:case.T
#     for i in 1:case.PBANDS
#         slice = vec(case.policies[:_BEST_monotonic].BellmanVals[t, :, i])
        
#         monotonicP[t, i] = issorted(slice)
#     end
# end

# hm = heatmap(Int.(monotonicP'), c = [:red, :green], 
#     legend = false, 
#     aspect_ratio = :equal, 
#     xlabel="5-min period", 
#     ylabel="State of Charge (MWh)", 
#     xlim=(1,case.T), 
#     ylim=(1,case.PBANDS),
#     size=(528,448)
# )




# for t = 1:case.T
#     c=contourf(1:PBANDS,1:case.bess.storageCapacityMWh+1,V[t,:,:],clims=(0,1.5*10^5),title="t=$t")
#     display(c)
# end


# p3d=surface(1:case.bess.storageCapacityMWh+1,1:case.T+1,V[:,:,1], camera = (210, 30))
# display(p3d)