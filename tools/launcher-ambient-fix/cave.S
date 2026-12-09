@ asteroid-launcher ambient fix: the code added after read() in ambientAlarmFired(). Built by build.sh.
@ LipstickCompositor::ambientAlarmFired(), after read(m_ambientAlarmFd): r0 = read result, r4 = this.
	.syntax unified
	.arm
	.text
	.global cave
cave:
	cmp	r0, #0
	bge	tick			@ the minute alarm expired: redraw (unchanged path)
	@ read() failed with ECANCELED: the wall clock moved against CLOCK_MONOTONIC. The kernel
	@ does that on every resume from suspend, and when the time is set. The alarm is still armed;
	@ ask how far its expiry (the next minute boundary) is.
	push	{r7}
	sub	sp, sp, #16		@ struct itimerspec (32-bit timespecs)
	ldr	r0, [r4, #132]		@ m_ambientAlarmFd
	mov	r1, sp
	movw	r7, #354		@ __NR_timerfd_gettime
	svc	#0
	cmp	r0, #0
	ldreq	r2, [sp, #8]		@ it_value.tv_sec
	ldreq	r3, [sp, #12]		@ it_value.tv_nsec
	add	sp, sp, #16
	pop	{r7}
	bne	tick			@ cannot tell: redraw, as before
	orrs	r1, r2, r3
	beq	tick			@ boundary passed (also when the alarm's own wake was cancelled)
	cmp	r2, #60
	bge	tick			@ clock went back past a minute
	@ Same minute on screen: no redraw. The alarm stays armed; drop the EPOLLWAKEUP hold.
	mov	r0, r4
	bl	releaseAmbientWakeup
	b	epilogue
tick:
	add	r0, r4, #144		@ the instruction the jump replaced (&m_ambientWakeupTimeout)
	b	after_hook
