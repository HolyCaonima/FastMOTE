# 连续光学场的 GPU 设计

[积分推导](optical-field.md) · [验证方案](optical-experiments.md) · [现有渲染器](weather.md)

这份文档描述建议实现。下文的布局、分支因子、缓存和调度是可检验的候选，已经接入的部分、实际格式和实测结果见 [Vulkan 实现记录](optical-live.md)。

```text
气候 VT / 程序场 / 模拟 / 编辑核
             ↓ 脏块编译                               太阳、局部光、地形
      物质系数 + 残差界                                  ↓
             ↓                    ┌─ Visibility ─→ 光源空间透射率
径向基 → 世界区间 + 共同消光前缀 ──┼─ Collision  ─→ 二次散射事件
                                  └─ Radiance   ← 入射光快照
                                          ↓
                            逐段 (C,T) → 相机或下一轮光照
```

三条分支从同一条弦提取不同信息。纯太阳遮挡到透射率为止。相机和光照迭代需要完整段响应。随机碰撞还要定位光学厚度达到阈值的位置。三者可以在不同深度停下。

## 1　把四件事分开选择

物理基决定能否积分，近似空间决定父子如何预测，索引决定怎样寻找区间，页池决定数据何时驻留。它们可以独立变化。比较时固定同一目标光学场、相同重建误差和更新频率，不能只比节点数。

| 候选 | 射线与积分 | 动态更新、精度与驻留 | 在本系统中的判断 |
|---|---|---|---|
| [稀疏八叉树](https://research.nvidia.com/sites/default/files/pubs/2010-02_Efficient-Sparse-Voxel/laine2010tr1_paper.pdf) | 立方体裁切简单，父子域嵌套，适合限制基函数。深树有多次依赖读取 | 细化八个八分体，细长斜层浪费，动态烟导致节点频繁变动 | 作为逻辑层次与基准遍历器。普通八叉树若在误差达标前很少下降，可能就是最优解 |
| [VDB](https://www.openvdb.org/documentation/doxygen/overview.html) / [GVDB](https://diglib.eg.org/items/38f63830-8a80-4b96-9c16-65e7186feaa2) 式宽树 | 大分支目录减少链长，常值区域可驻留在中间层。宽层本身不给出段积分 | 适合动态稀疏网格，宽节点全空或只有一个活跃项时表空间昂贵 | 借鉴多级查表和块内遍历。将常值 tile 扩展成带界的多项式 tile，保留中间层近似 |
| 哈希稀疏砖块与规则块网格 | 砖内 DDA、纹理读取和批量建模简单。缺少高层时长射线仍穿许多空砖 | 易随烟流更新，适合共享内存。哈希冲突、边界复制、父级回退要另行解决 | 作为工作集和阴影注入单元，另测“仅砖表加单层大块”是否已足够 |
| 层次四面体、最长边二分 | 线性有限元在一条弦上为一次，能沿斜界面贴合。跨面要追踪邻接与稳健求交 | 跟随几何很强，重网格、裂缝、退化薄单元与并行邻接困难 | 已有随形模拟网格时直接导入。可用[投影四面体](https://cgl.ethz.ch/teaching/scivis_common/Literature/ShirleyTuchman90.pdf)生成候选覆盖，不作为全球默认 |
| BVH / LBVH / 硬件 AABB | 适合少量细长核。包围盒互相重叠，遍历结果天然不构成无重叠光学区间 | 可 refit，重叠增长时需重建。透明排序和活动集合增加寄存器压力 | 动态核的局部加速器。低重叠时可能取代整棵局部格树。先收集支撑事件再积分 |
| [小波多分辨率](https://diglib.eg.org/server/api/core/bitstreams/aab9f86a-f9a0-4017-92ea-23a75f7f947e/content) | 天然分解粗项与细节。Haar 易积但不连续，线性提升格式能保持连续。小波能量小不保证某条弦误差小 | 适合压缩、渐进传输。重叠支撑需要邻域，负细节需物理约束 | 用于预测与编码。按积分误差丢弃系数，避免把正交性当作遮挡保证 |
| [稀疏体素 DAG](https://research.chalmers.se/publication/182658) | 重复子树可复用。共享的局部形状仍需实例的位置、光照和后景 | 动态写入要解除共享，浮点气象场精确重复很少 | 静态噪声词典与重复预制场适用，动态气候只共享基与模板 |
| 球面四叉树 × 分层高度基、各向异性 k-d 树 | 极薄球壳可用面积尺度存储。球面投影后弦上的局部多项式一般不再是多项式 | 天气图和层云占用少，跨面、极区与切线处要控制参数变形 | 当作生成坐标、驻留目录或真实径向基。局部弦在直角坐标求积。若有效结构长宽比很高，测按主轴单独二分 |
| 纯解析基列表 | 无建树，少量全球项成本固定 | 大尺度更新便宜，局部项多时近似线性扫描 | 保留作无云天空、均匀雾和少量核场的竞争基线 |

### 首版物理组织

1. 在球壳外边界、地形表面和点光距离处裁剪。全局径向项始终有效，不给 100 km 厚空气铺三维砖。球壳与局部域重叠时在同一弦上加各项。
2. 生成数据继续使用气候 VT。3D 局部域以 4,096 m 对齐的地固根为例，更远的根组成连续的二分祖先。粗目录可按球面候选列举可能相交的地固根。[现有虚拟列](../src/shaders/weather-page-grid.wgsl)按海平面投影共享气候，不能拿它当任意海拔烟团的 3D 地址。塔状云和高空发射必须用真实三维键。
3. 热层以 $2^3$ 分支为起点。若连续两次下降且中间层接受率低，合并访问为 $4^3$ 目录。保存 64 位存在掩码，分成两个 u32，用 `popcount` 找紧凑孩子。宽目录可以保留 8 个中间粗模型索引，避免为了省一次指针而丢失可直接接受的中间尺度。
4. 一块 $4^3$ 个三线性单元只需 $5^3$ 个共享顶点。相邻块的边界顶点有一个权威副本，发布时复制到邻块。宽目录与系数页分开分配。块外没有细尺度数据时仍能直接用祖先。
5. 少量可运动核可保留为外部局部基。每个顶层块持去重核列表或小型 BVH。为每个裁好区间只算核在本区间中的部分。若已经烘焙进物质页，必须同时撤掉独立贡献。活动集合超限时按事件分批归并、局部编译或进专用慢队列，禁止丢掉尾项。

是否保留一次分裂，取决于分裂后可节约的光学查询与照明代价。可用历史查询计数 $N_r$ 预测

$$
J=\sum_{r\in\{\mathrm{view,sun,secondary}\}} N_r\,
  (C_{\rm lookup}+C_{\rm primitive}+C_{\rm source}+C_{\rm recursion})
 +C_{\rm update}+\lambda M .
$$

在相同允许误差下选择较小的 $J$。$C$ 从实测成本拟合，$M$ 是驻留字节，$\lambda$ 把字节换成预算代价。超出硬误差界必须修复、请求或报告。历史模型不能放行不安全的段。

## 2　记录布局和内存

建议以下逻辑记录。具体实现由 [layout.ts](../src/gpu/layout.ts) 从 WGSL 声明读布局。CPU 与 Vulkan 反射做尺寸断言。示例中的字段可按需拆为 SoA。

```wgsl
struct OpticalNode {
    childBase : u32,  // compact children in octant order
    masks     : u32,  // logical children, models, support and flags
    model     : u32,  // decoded approximation at this level
    envelope  : u32,  // index into bounds and optional axial data
    page      : u32,  // virtual page record or pinned sentinel
    light     : u32,  // independent illumination cut
    epoch     : u32,  // parent/material dependency generation
    range     : u32,  // outward bounds across spectral bands
}
struct ModelHeader {
    templateSet : u32,
    coefficient : u32,
    encoding    : u32,
    scale       : f32,
}
struct Envelope {
    sigmaError : f32,  // upper bound for pointwise residual
    emitError  : f32,
    variation  : f32,  // oscillation of one axial primitive
    transverse0: f32,
    transverse1: f32,
    faceDelta  : f32,  // only for opposite faces of this axis
    flags      : u32,  // axis, validity and bounds class
    extra      : u32,  // spectral / support / other axis data
}
```

- `childBase` 为 32 位池内索引。孩子地址为 `base + countOneBits(mask & ((1u << k) - 1u))`。先验存在位与当前驻留位分开维护。物理页映射另存完整有符号键、级别、代次和依赖快照。跨帧不能把旧物理编号当稳定引用。
- 先读 32 B 头。只有发生候选验界时才读额外界。纯阴影不取源缓存。模型头可按同质页共享。热页用绝对控制值，冷页用有符号预测差。少量材料优先预组合成通道系数，材质多时用索引到独立稀疏模板表。轴向界按需启用，避免为每个空页付费。
- 压缩值可用块尺度和 16 位控制值。界必须向外取整，普通半精度最近舍入不足以包住真实范围。下溢、溢出、非有限值强制升精度或标为未知。$T$ 靠近 1 时优先保存光学厚度。沿射线在 FP32 中用分段累加或补偿求和。硬件纹理过滤和指数近似若未建立设备误差界，只可称为经验精度。
- 建议拆成节点、页表、模型与系数、界、局部核及列表、光照、工作队列、输出共 8 个存储绑定。有些是同一缓冲的不同区间。材质常量表可走 uniform，纹理走采样绑定。与当前满绑定的 `shade` 分离，给它输入已积分的传输对。不能直接给现有 `shade` 再加这些绑定。
- 举例，65,536 个头为 2 MiB，同数模型头 1 MiB，四个标量振幅乘八角点乘两字节为 4 MiB，同数完整界 2 MiB。另有 2,048 块 $5^3$ 顶点、四振幅、两字节共 1.953 MiB。32,768 个 RGB 九系数半精度角缓存约 1.688 MiB，按 64 B 对齐后 2 MiB。此例合计约 12.95 MiB，未含页表、核、光照双缓冲、快照、队列、对齐损耗、生成源和 VT。不能据此宣称比当前方案省显存。

## 3　统一查询与有序遍历

对固定的入射光快照，段响应是仿射映射。光照迭代变化时必须换快照。每个查询记录位置、单位方向、物理区间、色带、用途、足迹、绝对预算和版本。`Visibility` 只求 $T$。`Radiance` 求 $C,T$。`Collision` 查累计光学厚度首次达到随机目标的位置。三种查询可特化编译。

```text
Trace(ray, purpose, budget, snapshot):
    initialBudget = budget
    unresolvedFlags = 0
    if purpose == Collision:
        return locate(ray, sampleExponentialTarget())
    out = (0, 1)
    prefixUpper = 1
    work = deque()
    for interval in OrderedCover(ray, snapshot):
        # Cover partitions the entire chord, including parent-only gaps.
        work.push(interval)
        while work:
            I = work.popFront()
            material = resolveCandidateOrAvailableAncestor(I, snapshot)
            F = addOnSameSupport(radial, material.absoluteModel, I.liveKernels)
            depth = prefixPrimitiveAndBounds(F, I)
            if depth.identicallyZero and (purpose == Visibility or I.qUpper == 0):
                continue
            if purpose == Visibility:
                trial = transmissionOnly(depth)
            else:
                illum = lightInterval(I, snapshot)
                P = fitCandidate(depth, illum, I)
                trial = integrateAndBound(depth, P, illum, I, backgroundRange)
            if valid(trial) and canSpend(prefixUpper * trial.error, budget):
                budget -= prefixUpper * trial.error
                out = compose(out, trial.response)
                prefixUpper *= trial.transmissionUpper
                restUpper = 1 if purpose == Visibility else unprocessedRadianceUpper
                if prefixUpper * restUpper <= budget:
                    error = initialBudget - budget + prefixUpper * restUpper
                    return (out.C, 0), error, unresolvedFlags
                continue
            if missingDetail(I):
                requestVirtualPage(I, prefixUpper * trial.error, snapshot)
            action = bestAvailableRefinement(I, dominantError(trial))
            if action == splitSource:
                work.prepend(cutAtLightEvents(I), reuse=depth)
            else if action == splitMaterial:
                work.prepend(orderedChildIntervalsIncludingInheritedGaps(I))
            else if action == refinePrimitive:
                work.prepend(bisectOrRaiseOrder(I))
            else:
                result = integrateLeafOrReportUnknown(I, budget, snapshot)
                commitUsingSameBudgetRules(result)
    return out, initialBudget - budget, unresolvedFlags
```

- `OrderedCover` 从外壳和场景近远界开始。径向分段、局部根的进出点、核支撑和真实表面共同确定事件。遍历可按需生成下一个事件，无需先存全射线列表。只在区间被接受时提交一次。父节点下降后，所有孩子区间的并集必须恰好覆盖父弦。没有子项的八分体按父模型限制计算。稀疏表只列出有子项部分时，直接遍历列表会漏掉空隙里的父场。
- 使用半开区间和稳健 slab 测试。零方向单独处理，面对角和角点同时推进相等的出界轴。由同一个事件值产生前段终点和后段起点。局部块 DDA 可用整数边界和局部参数。不要通过固定增加世界距离 epsilon 来防死循环，它可能吞掉厘米级支撑。
- 控制栈深和寄存器。八分支用近远次序和碰到的分割平面生成子区间，一条非退化弦最多穿过四个八分体。深层存返回路径或短栈加溢出队列。栈满、队列满、页缺失、未知界和步数耗尽都要记录。粗结果可用于预览，严格模式须报告未满足精度，不能默认为透明或已收敛。
- 叶子还能用解析原函数时，优先按误差二分源项。非多项式但有界时做区间求积或带余项估计的自适应求积。只有没有便宜模型的有限支撑内才用距离步进。两套采样规则结果接近只说明观察到的误差小。若没有实际函数界，不能据此证明未漏窄脉冲。

## 4　段求解器与三类射线

按[积分推导第 5 节](optical-field.md)计算每个波段。下面用绝对误差。带上下标的量是区间端点，预测量带 hat，`depth` 包含所有重叠基的共同前缀。

```text
integrateAndBound(depth, P, illum, I, B):
    A, De, Dp = depth.predictedTotal, depth.endError, depth.prefixError
    if A == 0: P = zero
    W = stableMoments(A)                       # thin series or recurrence
    T = exp(-A)
    Tlo = exp(-(A + De))
    Thi = exp(-max(0, A - De))
    eT = max(Thi - T, T - Tlo)
    ep = -expm1(-Dp)
    C = dot(P.powerCoefficients, W)
    J, Jerror, Jabs = integrateSeparateEmission(depth, I)
    eta, epsJ, axial = boundSourceResidual(I, illum, P, exclude=J.model)
    H = attenuationLengthUpper(I)
    residual = min(eta * (1 - Tlo) + epsJ * H, axial)
    errors = [eT * farthestDistance(B, P.end), ep * (P.variationUpper + Jabs),
              residual, Jerror, roundingAndGeometryError]
    return {response:(C + J.value, T), transmissionUpper:Thi, error:sum(errors), terms:errors}
```

`Jabs` 为独立发射模型绝对值的距离积分上界。无法证明的候选界取正无穷，缺失的模型误差不可用零替代。`Visibility` 直接返回 $(0,T)$、$T^+$ 及 $e_T$，其预算单位是透射率。提前结束时用零代替剩余贡献，后景区间必须含零。若下游还要把相机段用于未知后景，须额外约束 $T$ 或输出整个响应区间。仅在某个后景上误差很小，不能证明任意合成都正确。

**二次射线的事件位置。** 确定性入射辐亮度查询沿用 `Radiance`。需要随机自由程时，对单波长取 $u_*=-\log(1-\xi)$，$\xi\in(0,1)$。以下是 `Collision` 分支的完整返回约定，命中立即结束外层遍历。

```text
locate(ray, target):
    prefix = [0, 0]
    for I in orderedIntervals:
        end = prefix + I.depthRange
        if end.hi < target:
            keepRefinementHandle(I)
            prefix = end
        else if prefix.hi < target and target <= end.lo:
            return invertMonotonePrefixWithBracket(I, prefix, target)
        else:
            tightenAmbiguousPrefixOrCurrentInterval()
            retryIncludingEarlierIntervalsIfNeeded()
    return escape
```

反求时用前缀的上下界缩小位置区间，平坦段走最左广义逆，不能用消光为零的点作 Newton 分母。若误差来自已跨过的段，必须能收紧那些段。预算不足时返回未解决。命中后按真实的 $\sigma_a/\sigma,b_j/\sigma$ 选吸收或散射分量，再按相函数采方向。近似逆只能用于明示偏差的实时模式，或配有可求值且覆盖所有真实事件的提案密度和正确权重。随机参考可用独立的分段上界做拒绝采样，含逃逸概率。各色带若共用事件须有完整谱权重，先做单波长参考。二次射线的方差与确定性积分误差分开记账。

**如何在显卡上调度。**

1. 先由地形 splat 提供最近不透明深度及表面辐亮度。用保守光栅化或外扩后的包围体，把稀疏活动根和核投影到屏幕小块，做计数、扫描、填表。近面相交、眼在盒内、亚像素支撑均要覆盖。溢出小块改走完整目录。球形大气始终在场。光栅只缩短候选表，最后的区间和前后关系由真实射线决定。
2. 每个小块共享根表。先试整段，常见的简单段在本线程合成。把复杂段和射线状态压入另一队列，按页、基类型重排后继续。不可把同一像素被拆开的有序贡献按原子到达次序混合。可为段分配有序编号后扫描，或把射线剩余任务整体搬走。前者并行度高，后者省带宽。
3. 太阳光束有共同方向，适合在光源空间并行扫描分段前缀。非相干的二次射线直接查世界目录。三者共享物质快照，各自有专门的入口。先以 compute 目录遍历为对照，只在节省的目录流量超过投影、扫描和排序开销时保留光栅预处理。
4. 每轮的输入和输出队列分离，间接调度参数由前一轮写入。相机前缀上界、预算、全局段序号和版本随队列携带。避免每段把全部临时系数写到显存。当前 [shade](../src/shaders/shade.wgsl) 的空气光、雾和天气贡献要按已迁移的路径逐项撤下，最终在表面着色和时序重建之间只做一次 $C+T L_{\rm surface}$。

## 5　光照从同一算子闭合

### 5.1　直射和阴影

在 $x$，令 $\ell$ 指向太阳，$E_\odot$ 为垂直于光束的直射辐照度，$V_g$ 为地形、行星或物体可见性。平行光对源项的贡献为

$$
q_\odot(x,\omega_o)=K(x,-\ell,\omega_o)\,E_\odot V_g(x,\ell)
 \exp\left(-\int_x^{\rm exit}\sigma\,ds\right).
$$

积分穿过空气、云水、雾和烟。云即使不在视线内，也会改变视线上空气的源项。点光用有限区间和辐照度衰减，面光与太阳盘要积方向。对一束光要过滤可见性和**透射率**的乘积，$\mathbb E[e^{-U}]\ne e^{-\mathbb E U}$。相函数在盘内变化剧烈时也须一起积。亮斑与孔洞不能先平均光学厚度再取指数。

首版将[已有深度列](../src/shaders/weather-light-map.wgsl)改作分段累计光学厚度和误差区间，参考 [Deep Shadow Maps](https://www.graphics.stanford.edu/papers/deepshadows/)。沿光方向存单调结点，插值残差过大就加结点。横向存足迹内的透射率范围和可见性断点。当太阳只移动很小角度，远处窄遮挡的投影仍可能移动很远。若没有足够紧的时空界就回查世界场。此时一块均匀雾可以只有一个物质模型，同时在阴影边界用很多个光照区间。

**怎样把光照缓存的误差送回遍历器。** 限于直射，若相函数和光源在小区间上恒定，令 $V_gT_\odot\in[v_-,v_+]$，模板 $j$ 的单位消光散射比例为 $\alpha_j$。则该模板的直射源函数区间为 $[s^-_j,s^+_j]=\alpha_j p_j E_\odot[v_-,v_+]$。其它入射项分别加区间。若 $P\in[P_-,P_+]$，则可取

$
\eta=\max_j\max(|s^-_j-P_+|,|s^+_j-P_-|).
$

直射可见性区间很宽时，先沿阴影断点切分。若只因不同配方的相函数差异而界太松，可同时取每个模板在总消光中的比例区间，在线性约束 $\sum_j w_j=1$ 下求 $\sum w_j s_j$ 的上下限。求上限时先分配每项下限，再按 $s_j^+$ 从大到小填满剩余比例，下限反向。这里 $j$ 包括纯吸收模板。小规模配方可直接展开。这个收紧步骤只在便宜的第一层测试未通过时使用。

### 5.2　多次散射与缓存

令 $\mathcal G_\sigma$ 把单位距离源沿特征线积分到接收点，$\mathcal K$ 是局部角积分算子。$b$ 包含透射后的边界光和介质自身发射。先假定边界出射固定。

$$
L=b+A L,\qquad A=\mathcal G_\sigma\mathcal K .
$$

核展开 $A^2$ 已含云到空气、空气到雾等交叉项。若要地面反弹，把表面反射作为同一未知向量的一部分，并加入介质到表面、表面到介质的传输，或将预给定地面反射列为边界近似。只做独立的各介质多散射表相加会丢失这些交叉项。

两种可比较的执行办法如下。

- **直接迭代。** 显式表示太阳直达束 $b_\odot$，漫射缓存只存 $D=L-b_\odot$。迭代 $D^{k+1}=b-b_\odot+A b_\odot+A D^k$。因此 $A b_\odot$ 在每次新解中只加一次。相机求 $q$ 时直接太阳单独算，其余取 $D$。接近点光或地面边界时需要单独的方向项。使用前一轮只读、后一轮写入的 Jacobi 调度。
- **晴空作为已知解。** 若晴空满足 $L_0=b_0+A_0L_0$，则 $L=L_0+\Delta$，有
  $$
  (I-A)\Delta=(b-b_0)+(A-A_0)L_0 .
  $$
  云影产生的负修正和新增散射同时出现。$A-A_0$ 包括消光路径变化。若现有 LUT 只是近似解，右侧再加 $b_0+A_0L_0-L_0$。只有能取得所需位置和方向的场值时才能这样使用 LUT。纯屏幕晴空颜色不足以作基解。两个办法单独试验，避免把晴空或一次散射算两遍。

受[参与介质辐亮度缓存](https://cs.dartmouth.edu/~wjarosz/publications/jarosz08radiance.html)启发，建议世界空间探针存低频入射光。对旋转对称相函数，取正交归一球谐基，卷积的第 $l$ 阶乘子为 $2\pi\int_{-1}^1p(v)P_l(v)\,dv$。HG 对应 $g^l$，不同粒径按各自散射系数加权。强前向瓣、窄光束和地形遮挡不能假设九个系数足够。用独立方向瓣或额外射线处理高频，记录截断、插值、时间滞后和噪声。未经验证的球谐负值钳制会改变能量。

若可在给定范数下证明 $\|A\|\le\rho<1$，则任意近似场 $L'$ 的误差不超过 $\|b+A L'-L'\|/(1-\rho)$。这是几何级数界。若只测了若干探针的残差，或高反照率使 $\rho$ 逼近 1，不能据此担保整幅图收敛。可测低阶扩散修正是否加速厚云内部的收敛，仍用原方程残差验收。没有角向或迭代界时，只能报告**给定光照快照下的段积分误差**和独立光照误差统计。

## 6　坐标、驻留和动态更新

### 6.1　先保住厘米，再算光

[现有相机上传](../src/gpu/frame.ts)把整数坐标钳在 $\pm2\times10^9$ 步。步长为 $1/256$ m 时，单轴覆盖约 $\pm7812.5$ km。超出后余数会变大。这对远眺有用，不能单独承担任意轨道到局部的精确寻址。

建议每轴用有符号 32 位 4096 m 地固块号、块内 $1/256$ m 的 20 位整数和小数余量。负坐标用向下取整。相邻块先在整数域做差再转浮点。较远的两点分开保存高低部分，禁止将行星半径加上厘米再转成单精度。层次键用独立的根坐标、深度和根内 Morton 路径。4096 m 下降 19 级得到 7.8125 mm，路径 57 位，用两个 u32。一个 64 位 Morton 码不能同时覆盖行星和厘米。层次表示可寻址的精度，实际需要多少页由光学误差决定。

- 长弦在块入口重设局部原点和距离，跨块传递整数边界编号与小余量。避免用相距几千公里的两个 FP32 参数相减求微小段长。用补偿乘加或高低双字计算入射点，近切球壳走稳定二次求根。局部高度相对已知块中心半径有理化求差。细小地形用已有高度场。
- 射线方向的误差也会放大，横向位移约 $s\delta\theta$。若一千万米外仍要定位 1 cm 针孔，方向精度须到约 $10^{-9}$ rad，单精度方向不够。可用 CPU 双精度构造视锥基并拆高低字，为高精参考单独追踪。普通像素按实际角足迹过滤。远处亚像素薄烟可影响覆盖率，不能仅凭远就删除。
- 全程用同一世界时刻和地固风场。局部切平面只作编辑、仿真或寻址坐标，跨面后用世界位置重新投影。气候沿球面共享，烟的厚度、风向和散射方向仍保留三维分量。运动重投影用物质速度，投影到地面的云影另算光源变化。

### 6.2　从 VT 到光学页

```text
compile(nextTime, previous):
    dirty = sweptSupports(old, new) + changedClimateAndNoisePages + seamNeighbours
    evaluateMaterialTemplates(dirty, nextTime)
    fitCoarseModelsAndConstraintsBottomUp(dirty)
    decodePredictionsAndPackResidualsTopDown(dirty)
    certifyDecodedLeavesAgainstGenerator(dirty)
    reduceBoundsAndOptionalAxialPrimitivesBottomUp(dirty)
    buildOrInvalidateDependentSunColumnsAndLightPages(dirty, sun, terrain)
    publishCompleteFamiliesAndConsistentVersionsAtFrameBoundary()
```

- 父模型、子残差、源页和边界样本需同一版本。源页改变可利用物理页到消费块的反向引用表。更新父模型会扩大脏域，预留旧版本，按受影响子树重基准。页表双缓冲，旧池等 GPU 栅栏后回收。发布时整组孩子和公共面一起切换。
- 生成器已知沿时间变化率上限 $M_t$ 时，旧模型额外的逐点误差可用 $M_t\Delta t$。纯平流可取速度界乘空间梯度界，还要加生成和消散速率。时间过期、传送、爆发、阈值跳变不能用旧的均匀界。新物质来不及编译时，注入带支撑的局部核或走可计界的临时生成路径。
- 常驻全局基、粗祖先和被引用的边界数据。相机、太阳和二次射线产生同一键的请求，汇总预计可降低的加权误差，除以增量构建和驻留代价排序。超过硬预算的块独立报告。近未来视锥影响预取。回收使用滞回，静帧收敛后保持选择。非驻留不能修改世界场的定义。
- 改变某块的消光会影响朝光源反方向延伸的受影区域。光照缓存记录太阳方向、遮挡列、物质、地形及入射邻域的版本。直射先使受影响的整段列失效，间接照明随迭代传播失效。在未知依赖范围内保守扩大，不能只标记烟团自身。光源变化通常不触发物质页重写。

### 6.3　方向界怎样建

[双精度实现](../scripts/optical-integrals.mjs)的 `axialEnvelope` 从规则砖内的三线性残差顶点出发。沿选定轴扫描每条顶点线。每一段高度 $h$，起末残差 $r_0,r_1$，原函数的二次 Bernstein 控制值依次是

$$
F_0,\qquad F_1=F_0+\tfrac h2r_0,\qquad F_2=F_1+\tfrac h2r_1 .
$$

把 $F_2$ 带到下一层。横向仍是双线性。对所有控制值取极差给 $V$，同一控制层相邻顶点差除以物理间距的绝对最大值给两个 $G$。首面原函数为零，用末面的绝对最大值给相对面差界。单轴线性工作量，暂存两个横截面。GPU 可按砖块并行，先做轴向扫描，再做组内归约。上层若只存几个标量，无法恢复各线上的前缀函数。可选择保留压缩面函数加界、只在中层计算该界，或退回[积分推导第 6 节](optical-field.md)的逐点界。

这里的输入是已解码细场减粗模型限制。若相对于真实生成器另有逐点误差 $\epsilon_g$，要再加 $\ell\epsilon_g$。不能把它当作会抵消的已知残差。粗细混合和断面需要先统一分段。当前原型只验证同一砖内的连续多项式。

## 7　什么情况下能赢

以一帧为单位估计

$$
C_{\rm frame}\simeq C_{\rm dirty}+C_{\rm light}+C_{\rm bin}
 +\sum_r (N_n c_n+N_a c_a+N_p c_p+N_q c_q+N_f c_f)+C_{\rm queues}.
$$

各项分别是节点访问、界评估、基积分、光源查询、数值回退及队列开销。计数可解释为何变快，帧耗还取决于缓存、带宽、寄存器和线程束中最慢的射线。每帧读一亿个 32 B 节点且均未命中缓存就是 3.2 GB，60 帧下仅此项就达 192 GB/s。先看访问的字节是否值得，再扩大节点。

| 压力 | 预期表现 | 优先试验 |
|---|---|---|
| 无云轨道、长掠射 | 空间很大，物质很简单。球壳误差逼着解析段反复二分 | 带界的径向原函数表，与局部切线界混用 |
| 多层云、太阳低 | 太阳可见性决定源变化频率，物质界通过也要细分 | 缓存光照段，重用同一消光前缀，实测阴影列更新 |
| 紧支撑核大量重叠 | 支撑事件与排序压倒原函数成本 | 测局部编译分界点，核列表与 BVH 分开比较 |
| 贴脸湍流、爆发与风暴 | 高频覆盖整个可见域，脏页重建可能比直接算更贵 | 近场小砖、局部求积、精简轴向界，统计峰值更新 |
| 冷启动与快速下降 | 缺页多，宽目录与队列挤占工作集 | 固定粗表示，比较预取、整族发布、丢弃细页后的误差 |
| 近水平穿过薄层 | 轴界分母小，正负抵消不存在 | 换轴、保底界、按真实支撑切分，禁止强行接受 |

对固定低阶模型且光照可积的区间，消光和源积分代价与几何长度无直接比例关系。若每个细胞内都有不可预测的亮暗变化，至少要读到这些信息。此时最坏成本仍可线性增长，甚至比等距步进更大。能否在目标天气中胜出，见[实验计划](optical-experiments.md)。
