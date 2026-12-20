**abbas做了什么？**

第一，利用线性分组码的性质，将矩阵校验转换成 Syndrome 异或运算。

第二，利用整数分拆的规律，将重复的候选生成过程转换成固定物理互连与并行计算。

第三，利用时分复用，让同一套三寄存器架构支持更高 Hamming Weight 的搜索。


# ABBAS_SCHEDULE

这里是整个硬件架构的数学基础。

作者将 Logistic Weight 记为 \(m\)，将 Hamming Weight 记为 \(P\)。

整数分拆需要满足：
\[
\begin{cases}
\lambda_1+\lambda_2+\cdots+\lambda_P=m\\
N\geq\lambda_1>\lambda_2>\cdots>\lambda_P\geq1
\end{cases}
\]

注意，\(\lambda_i\) 是可靠性排名，不是 LLR 数值，也不是 Syndrome 数值。

## 当P=2时：

因为：
\[
\lambda_1=m-\lambda_2
\]

所以只需要确定 \(\lambda_2\)，就可以确定整个整数分拆。

更重要的是，如果将两组数据分别按照相反的顺序存放，只需要将对应位置连接起来，就可以同时得到所有组合。

这就是后面 SR1 逆序、SR2 正序 的来源。

## 当P=3时:

\[
\lambda_1=m-\lambda_2-\lambda_3
\]

作者发现，只要固定 \(\lambda_3\)，那么 \(\lambda_1\) 和 \(\lambda_2\) 仍然具有一减一增的规律。

## 确定整数分拆边界
原论文 PDF 第 6 页的 Lemma 1 给出了各个整数的上界。

将作者的严格不等式写成便于 RTL 使用的整数形式：
\[
\boxed{
\lambda_i^{\max}
=\left\lfloor
\frac{m-\sum_{j=i+1}^{P}\lambda_j
-\frac{i(i-1)}2}{i}
\right\rfloor
}
\]

这个表达式表示满足严格降序要求的整数上界，实际还要满足码长约束。

稍作推导即可得到。

例如固定 \(\lambda_3=a\)，由于三个整数必须互不相同，最小组合为：
\[
(a+2,a+1,a)
\]

因此：
\[
3a+3\le m
\]

也就得到：
\[
\lambda_3^{\max}
=\left\lfloor\frac{m-3}{3}\right\rfloor
\]

对于 \(m=20\)：
\[
\lambda_3^{\max}=5
\]

同理，对于 P=4：
\[
\lambda_4^{\max}
=\left\lfloor\frac{m-6}{4}\right\rfloor
=3
\]

这两个数字 5 和 3，直接决定了 Fig.5 中 Bus 的数量和 Fig.9 中时分复用的次数。

令 m=20、M=5、L=2(M+1)=12。每个“槽”存一个 R 位伴随式，寄存器容量为 L×R、L×R、M×R 位。

我们用 \(l,j,b\) 分别表示三个寄存器的物理槽位编号，均从 1 开始。
\[
\boxed{SR_1[l]=s_{m-l}}
\]

\[
\boxed{SR_2[j]=s_j}
\]

\[
\boxed{SR_3[b]=s_b}
\]

这是后面所有固定互连公式的基础。

| 符号 | 含义 |
| :--- | :--- |
| \(l,j,b\) | 寄存器物理槽位 |
| \(\lambda_1,\lambda_2,\lambda_3\) | 整数分拆中的可靠性排名 |
| \(s_i\) | 该排名对应的 Syndrome 向量 |
| \(m\) | 当前 Logistic Weight |

物理槽位和可靠性排名并不总是相同。

**P=2**: 
\[
\boxed{
check_j=s_c\oplus SR_1[j]\oplus SR_2[j]
}
\]

**P=3**: 
\[
\boxed{
check_{b,j}
=s_c\oplus SR_1[j+b]
\oplus SR_2[j]\oplus SR_3[b]
}
\]

有效性判断!!!!! 不能重复翻同一位，翻过的不能翻（VAL_SR1 > VAL_SR2）

**对于 P=4：**
\[
\lambda_1+\lambda_2+\lambda_3+\lambda_4=m
\]

固定：
\[
\lambda_4=a
\]

将第四个 Syndrome 提前合并到 \(s_c\) 中：
\[
\boxed{s_{\mathrm{comp}}=s_c\oplus s_a}
\]

原来的校验公式：
\[
s_c\oplus s_{\lambda_1}\oplus
s_{\lambda_2}\oplus s_{\lambda_3}
\oplus s_{\lambda_4}
\]

就变成了：
\[
\boxed{
s_{\mathrm{comp}}\oplus
s_{\lambda_1}\oplus s_{\lambda_2}
\oplus s_{\lambda_3}
}
\]

你会发现，它又变回了与 P=3 类似的形式。

仅仅改变 \(s_{\mathrm{comp}}\) 还不够。因为固定 \(\lambda_4=a\) 后，还必须保证：
\[
\lambda_1>\lambda_2>\lambda_3>a
\]

因此 SR1、SR2、SR3 的内容也需要重新排列。
8.1 从数学上重新推导窗口
为了复用原有固定连接：
\[
l=j+b
\]

我们定义：
\[
\lambda_2=j+a
\]

\[
\lambda_3=b+a
\]

那么：
\[
\begin{aligned}
\lambda_1
&=m-\lambda_2-\lambda_3-\lambda_4\\
&=m-(j+a)-(b+a)-a\\
&=m-3a-j-b\\
&=m-3a-l
\end{aligned}
\]

于是得到一套便于 RTL 实现的窗口公式：
\[
\boxed{
\begin{aligned}
SR_1[l]&=s_{m-3a-l}\\
SR_2[j]&=s_{j+a}\\
SR_3[b]&=s_{b+a}
\end{aligned}
}
\]

请特别注意，这组公式是我们根据论文 Fig.8/9 的固定互连关系整理出的逻辑窗口映射，并非作者原文直接列出的这组三个公式。原图中还有禁用槽位，需要额外处理。

最重要的结果是：窗口内容发生变化，但固定连线 \(l=j+b\) 不发生变化。

对于P=4的情况，$\lambda_4$只能取1,2,3，时分复用同一套硬件，迭代三次周期即可完成。

![alt text](image.png)

![alt text](image-1.png)


V2b 中要实现的 ABBAS_SCHEDULE
![alt text](image-2.png)

# Bitonic Sorter

而 Bitonic Sorter 是一种固定连接的排序网络。

它的基本硬件单元是 Compare-And-Swap（CAS）

![alt text](image-3.png)

对于 \(N=2^d\)，标准 Bitonic 网络具有：
\[
\text{比较层数}=\frac{d(d+1)}2
\]

\[
\text{CAS数量}=\frac{N}{4}d(d+1)
\]

当前 N=31，可以补齐到 32：
\[
d=\log_2 32=5
\]

所以标准完整网络包含：
\[
15\text{ 个比较层}
\]

\[
240\text{ 个 CAS 单元}
\]

作者将 Bitonic 网络划分为 \(\log_2 N\) 个流水线阶段，而不是每个比较层都插入寄存器。

因此对我们的 32 输入网络，按照作者的分组思想可以设计为 5 个流水线阶段。实际的 start-to-done 延迟还需要结合输入输出寄存器及控制信号测量。

| 排序器 | 排序工作方式 | 特点 |
| :--- | :--- | :--- |
| V1 冒泡排序 | 465 周期顺序比较 | 面积与时序、周期之间的权衡 |
| V2c Bitonic | 240 个 CAS 构成固定网络 | 高度并行，延迟低，但硬件开销增加 |
| 论文分段 Bitonic | 多个较小的排序器 | 降低硬件开销，但排序不再全局精确 |

论文 Fig.13 中分段排序器将各个子排序器的输出交错排列，并没有进行一次完整的全局归并，因此会影响可靠性排名。

这也是为什么 V2c 先复现非分段的精确 Bitonic 排序器，暂时不实现近似分段排序。论文 Section V-C 对这些权衡进行了实验分析。

| 功能 | 核心公式 |
| :--- | :--- |
| 初始 Syndrome | \(s_c=H\hat y^T\) |
| 最大整数 | \(\lambda_1=m-\sum_{i=2}^P\lambda_i\) |
| 三整数最小项上界 | \(\lambda_3^{\max}=\lfloor(m-3)/3\rfloor\) |
| 四整数最小项上界 | \(\lambda_4^{\max}=\lfloor(m-6)/4\rfloor\) |
| P=2/3，SR1 | \(SR_1[l]=s_{m-l}\) |
| P=2/3，SR2 | \(SR_2[j]=s_j\) |
| P=2/3，SR3 | \(SR_3[b]=s_b\) |
| P=2 固定连接 | \(l=j\) |
| P=3/4 固定连接 | \(l=j+b\) |
| P=4 公共 Syndrome | \(s_{\mathrm{comp}}=s_c\oplus s_a\) |
| P=4，SR1 | \(SR_1[l]=s_{m-3a-l}\) |
| P=4，SR2 | \(SR_2[j]=s_{j+a}\) |
| P=4，SR3 | \(SR_3[b]=s_{b+a}\) |
| 命中判断 | `lane_valid && (check == '0)` |